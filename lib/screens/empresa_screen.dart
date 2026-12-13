import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../db/backup.dart';
import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../shared/validation.dart';
import '../theme.dart';
import '../widgets/pagina.dart';

const _larguraAssinatura = 720; // mesmo canvas do desktop (720x160)
const _alturaAssinatura = 160;

/// Aba Empresa (CompanyPage do desktop): perfil da empresa e, abaixo, backup e restauração.
class EmpresaScreen extends StatefulWidget {
  const EmpresaScreen({super.key, required this.db, required this.aoTrocarBanco});
  final Database db;

  /// Recebe a conexão nova depois de uma restauração (ou a reaberta depois de uma falha).
  final ValueChanged<Database> aoTrocarBanco;

  @override
  State<EmpresaScreen> createState() => _EmpresaScreenState();
}

class _EmpresaScreenState extends State<EmpresaScreen> {
  late final _empresa = EmpresaRepo(widget.db);
  final _nome = TextEditingController();
  final _razaoSocial = TextEditingController();
  final _cnpj = TextEditingController();
  final _telefone = TextEditingController();
  String? _logo;
  String? _assinatura;
  final _tracos = <List<Offset>>[]; // assinatura desenhada, em coordenadas de 0 a 1
  bool _carregando = true;
  bool _salvando = false;
  bool _desenhando = false; // trava a rolagem enquanto o dedo está na área de desenho
  String? _erro;

  late Future<DateTime?> _ultimo = ultimoBackup(widget.db);
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    for (final c in [_nome, _razaoSocial, _cnpj, _telefone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final e = await _empresa.obter();
      if (!mounted) return;
      setState(() {
        _nome.text = e.nomeFantasia;
        _razaoSocial.text = e.razaoSocial;
        _cnpj.text = maskCnpj(e.cnpj);
        _telefone.text = maskPhone(e.telefone);
        _logo = e.logo;
        _assinatura = e.assinatura;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = mensagemErro(e);
        });
      }
    }
    if (mounted) {
      setState(() {
        _carregando = false;
      });
    }
  }

  Future<void> _escolherImagem(String prefixo) async {
    setState(() {
      _erro = null;
    });
    try {
      final arquivo = await FilePicker.pickFile(
        type: FileType.image,
        dialogTitle: prefixo == prefixoLogo ? 'Selecionar logo' : 'Selecionar assinatura',
      );
      if (arquivo == null) return;
      if ((arquivo.lengthSync() ?? 0) > limiteImagemBytes) {
        throw DpayErro('Escolha uma imagem PNG, JPG ou WebP de até 5 MB.');
      }
      final nome = await _empresa.guardarImagem(prefixo, arquivo.extension ?? '', await arquivo.readAsBytes());
      if (!mounted) return;
      setState(() {
        if (prefixo == prefixoLogo) {
          _logo = nome;
        } else {
          _assinatura = nome;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = mensagemErro(e);
        });
      }
    }
  }

  Future<void> _salvar() async {
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      // Como no desktop, a assinatura desenhada substitui a enviada ao salvar.
      var assinatura = _assinatura;
      if (_tracos.isNotEmpty) {
        assinatura = await _empresa.guardarImagem(prefixoAssinatura, 'png', await _assinaturaPng());
      }
      await _empresa.salvar(
        nome: _nome.text,
        razaoSocial: _razaoSocial.text,
        cnpj: _cnpj.text,
        telefone: _telefone.text,
        logo: _logo,
        assinatura: assinatura,
      );
      if (!mounted) return;
      setState(() {
        _assinatura = assinatura;
        _tracos.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Perfil da empresa salvo.')));
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = mensagemErro(e);
        });
      }
    }
    if (mounted) {
      setState(() {
        _salvando = false;
      });
    }
  }

  Future<Uint8List> _assinaturaPng() async {
    final gravador = ui.PictureRecorder();
    _PinturaAssinatura(_tracos)
        .paint(Canvas(gravador), Size(_larguraAssinatura.toDouble(), _alturaAssinatura.toDouble()));
    final imagem = await gravador.endRecording().toImage(_larguraAssinatura, _alturaAssinatura);
    try {
      final dados = await imagem.toByteData(format: ui.ImageByteFormat.png);
      return dados!.buffer.asUint8List();
    } finally {
      imagem.dispose();
    }
  }

  Future<void> _executar(Future<String?> Function() acao) async {
    final avisos = ScaffoldMessenger.of(context); // a restauração recria esta tela
    setState(() {
      _ocupado = true;
    });
    String? mensagem;
    try {
      mensagem = await acao();
    } catch (e) {
      mensagem = mensagemErro(e);
    }
    if (mensagem != null) avisos.showSnackBar(SnackBar(content: Text(mensagem)));
    if (!mounted) return;
    setState(() {
      _ocupado = false;
      _ultimo = ultimoBackup(widget.db);
    });
  }

  Future<String?> _exportar() async {
    final bytes = await gerarBackup(widget.db);
    final agora = DateTime.now();
    final hora = [agora.hour, agora.minute, agora.second].map((n) => n.toString().padLeft(2, '0')).join();
    final destino = await FilePicker.saveFile(
      fileName: 'dPay-backup-${dataIso(agora)}-$hora.zip',
      bytes: bytes,
      mimeType: 'application/zip',
      dialogTitle: 'Exportar backup dPay',
    );
    if (destino == null) return null;
    await registrarBackup(widget.db);
    return 'Backup exportado com sucesso.';
  }

  Future<String?> _restaurar() async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restaurar backup'),
        content: const Text(
          'Restaurar este backup substituirá os dados atuais. Antes da substituição, '
          'será criado um backup de segurança. Deseja continuar?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restaurar')),
        ],
      ),
    );
    if (confirmado != true) return null;
    final arquivo = await FilePicker.pickFile(dialogTitle: 'Restaurar backup dPay');
    if (arquivo == null) return null;

    final db = widget.db;
    final copia = File(p.join(p.dirname(db.path), 'dpay-restauracao.tmp'));
    try {
      if ((arquivo.lengthSync() ?? 0) > limiteBackupBytes) throw DpayErro('O backup excede o limite de 50 MB.');
      final saida = copia.openWrite();
      await saida.addStream(arquivo.readAsByteStream());
      await saida.close();
      widget.aoTrocarBanco(await restaurarBackup(db, copia.path));
      return 'Backup restaurado.';
    } catch (_) {
      if (!db.isOpen) widget.aoTrocarBanco(await abrirBanco(db.path)); // a troca falhou e o banco anterior voltou
      rethrow;
    } finally {
      if (await copia.exists()) await copia.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          physics: _desenhando ? const NeverScrollableScrollPhysics() : null,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const Cabecalho(
              secao: 'CONFIGURAÇÕES',
              titulo: 'Perfil da empresa',
              descricao: 'Identificação e assinatura usadas nos recibos emitidos.',
            ),
            if (_carregando)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('Carregando perfil da empresa…', style: TextStyle(color: corTextoSecundario)),
              )
            else ...[
              _Superficie(children: _identificacao()),
              _Superficie(children: _identidadeVisual()),
              if (_erro != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(_erro!, style: const TextStyle(color: corErro)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                child: FilledButton(
                  onPressed: _salvando ? null : _salvar,
                  child: Text(_salvando ? 'Salvando…' : 'Salvar perfil'),
                ),
              ),
            ],
            _Superficie(
              children: [
                const RotuloSecao('Backup e restauração'),
                const Text(
                  'O arquivo inclui o banco de dados e as imagens da empresa.',
                  style: TextStyle(color: corTextoSecundario),
                ),
                const SizedBox(height: 8),
                FutureBuilder(future: _ultimo, builder: (context, snap) => _status(snap)),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: _ocupado ? null : () => _executar(_exportar),
                  child: const Text('Exportar backup'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _ocupado ? null : () => _executar(_restaurar),
                  child: const Text('Restaurar backup'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _identificacao() => [
    const RotuloSecao('Identificação'),
    const SizedBox(height: 8),
    TextField(
      controller: _nome,
      decoration: const InputDecoration(labelText: 'Nome da empresa *'),
      textCapitalization: TextCapitalization.words,
      inputFormatters: [LengthLimitingTextInputFormatter(120)],
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _razaoSocial,
      decoration: const InputDecoration(labelText: 'Razão social'),
      textCapitalization: TextCapitalization.words,
      inputFormatters: [LengthLimitingTextInputFormatter(160)],
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _cnpj,
      decoration: const InputDecoration(labelText: 'CNPJ', hintText: '00.000.000/0000-00'),
      keyboardType: TextInputType.number,
      inputFormatters: [Mascara(maskCnpj)],
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _telefone,
      decoration: const InputDecoration(labelText: 'Telefone', hintText: '(00) 00000-0000'),
      keyboardType: TextInputType.phone,
      inputFormatters: [Mascara(maskPhone)],
    ),
  ];

  List<Widget> _identidadeVisual() {
    const titulo = TextStyle(fontWeight: FontWeight.w600);
    const apoio = TextStyle(color: corTextoSecundario);
    final logo = _empresa.imagem(_logo);
    final assinatura = _empresa.imagem(_assinatura);
    return [
      const RotuloSecao('Identidade visual'),
      const Text('Logo', style: titulo),
      const Text('PNG, JPG ou WebP · até 5 MB.', style: apoio),
      if (logo != null) _Previa(logo, altura: 72, descricao: 'Prévia do logo'),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () => _escolherImagem(prefixoLogo),
        child: Text(logo != null ? 'Trocar imagem' : 'Escolher imagem'),
      ),
      const Divider(height: 32),
      const Text('Assinatura da empresa', style: titulo),
      const Text('Envie uma imagem ou desenhe abaixo.', style: apoio),
      if (assinatura != null) _Previa(assinatura, altura: 64, descricao: 'Prévia da assinatura'),
      const SizedBox(height: 8),
      OutlinedButton(onPressed: () => _escolherImagem(prefixoAssinatura), child: const Text('Enviar imagem')),
      const SizedBox(height: 12),
      Row(
        children: [
          const Text('Desenhar assinatura', style: titulo),
          const Spacer(),
          TextButton(
            onPressed: () => setState(() {
              _tracos.clear();
            }),
            child: const Text('Limpar'),
          ),
        ],
      ),
      AspectRatio(
        aspectRatio: _larguraAssinatura / _alturaAssinatura,
        child: LayoutBuilder(
          builder: (context, area) {
            Offset relativo(Offset o) =>
                Offset((o.dx / area.maxWidth).clamp(0, 1), (o.dy / area.maxHeight).clamp(0, 1));
            return Semantics(
              label: 'Área para desenhar a assinatura da empresa',
              child: Listener(
                onPointerDown: (e) => setState(() {
                  _desenhando = true;
                  _tracos.add([relativo(e.localPosition)]);
                }),
                onPointerMove: (e) => setState(() {
                  _tracos.last.add(relativo(e.localPosition));
                }),
                onPointerUp: (_) => setState(() {
                  _desenhando = false;
                }),
                onPointerCancel: (_) => setState(() {
                  _desenhando = false;
                }),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: corCanvas,
                    border: Border.all(color: corBorda),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: CustomPaint(painter: _PinturaAssinatura(_tracos), size: Size.infinite),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }

  Widget _status(AsyncSnapshot<DateTime?> snap) {
    if (snap.hasError) return Text(mensagemErro(snap.error!), style: const TextStyle(color: corErro));
    if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 20);
    final ultimo = snap.data;
    if (ultimo == null) {
      return const Text('Nenhum backup exportado ainda.', style: TextStyle(color: corPendente));
    }
    final dias = DateTime.now().difference(ultimo).inDays;
    final hora = '${ultimo.hour.toString().padLeft(2, '0')}:${ultimo.minute.toString().padLeft(2, '0')}';
    return Text(
      'Último backup exportado em ${dataBr(dataIso(ultimo))} $hora${dias > 30 ? ' · mais de 30 dias' : ''}',
      style: TextStyle(color: dias > 30 ? corPendente : corTextoSecundario),
    );
  }
}

/// Superfície plana com borda, uma por seção (sem card dentro de card).
class _Superficie extends StatelessWidget {
  const _Superficie({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: corBorda),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _Previa extends StatelessWidget {
  const _Previa(this.arquivo, {required this.altura, required this.descricao});
  final File arquivo;
  final double altura;
  final String descricao;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Image.file(arquivo, height: altura, semanticLabel: descricao),
      ),
    );
  }
}

/// Traços da assinatura, guardados de 0 a 1 para desenhar em qualquer tamanho (tela ou PNG 720x160).
class _PinturaAssinatura extends CustomPainter {
  _PinturaAssinatura(this.tracos);
  final List<List<Offset>> tracos;

  @override
  void paint(Canvas canvas, Size size) {
    final pincel = Paint()
      ..color = corTexto
      ..strokeWidth = size.width * 3 / _larguraAssinatura
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final traco in tracos) {
      final pontos = [for (final o in traco) Offset(o.dx * size.width, o.dy * size.height)];
      if (pontos.length == 1) {
        canvas.drawPoints(ui.PointMode.points, pontos, pincel);
        continue;
      }
      final caminho = Path()..moveTo(pontos.first.dx, pontos.first.dy);
      for (final ponto in pontos.skip(1)) {
        caminho.lineTo(ponto.dx, ponto.dy);
      }
      canvas.drawPath(caminho, pincel);
    }
  }

  @override
  bool shouldRepaint(_PinturaAssinatura antiga) => true;
}
