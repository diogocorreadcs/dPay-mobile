import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../shared/validation.dart';
import '../theme.dart';
import '../widgets/assinatura.dart';
import '../widgets/pagina.dart';

/// Aba Empresa (CompanyPage do desktop): perfil da empresa. Backup e restauração ficam em Configurações.
class EmpresaScreen extends StatefulWidget {
  const EmpresaScreen({super.key, required this.db});
  final Database db;

  @override
  State<EmpresaScreen> createState() => _EmpresaScreenState();
}

class _EmpresaScreenState extends State<EmpresaScreen> {
  late final _empresa = EmpresaRepo(widget.db);
  final _nome = TextEditingController();
  final _razaoSocial = TextEditingController();
  final _cnpj = TextEditingController();
  final _telefone = TextEditingController();
  final _pix = TextEditingController();
  String? _logo;
  String? _assinatura;
  final _desenho = AssinaturaDesenhada();
  bool _carregando = true;
  bool _salvando = false;
  bool _desenhando = false; // trava a rolagem enquanto o dedo está na área de desenho
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    for (final c in [_nome, _razaoSocial, _cnpj, _telefone, _pix]) {
      c.dispose();
    }
    _desenho.dispose();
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
        _pix.text = e.pix;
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
      if (!_desenho.vazia) {
        assinatura = await _empresa.guardarImagem(prefixoAssinatura, 'png', await _desenho.png());
      }
      await _empresa.salvar(
        nome: _nome.text,
        razaoSocial: _razaoSocial.text,
        cnpj: _cnpj.text,
        telefone: _telefone.text,
        pix: _pix.text,
        logo: _logo,
        assinatura: assinatura,
      );
      if (!mounted) return;
      setState(() {
        _assinatura = assinatura;
      });
      _desenho.limpar();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          physics: _desenhando ? const NeverScrollableScrollPhysics() : null,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const Cabecalho(
              secao: 'EMPRESA',
              titulo: 'Perfil da empresa',
              descricao: 'Identificação e assinatura usadas nos recibos emitidos.',
            ),
            if (_carregando)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('Carregando perfil da empresa…', style: TextStyle(color: corTextoSecundario)),
              )
            else ...[
              Superficie(children: _identificacao()),
              Superficie(children: _identidadeVisual()),
              if (_erro != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(_erro!, style: TextStyle(color: corErro)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                child: FilledButton(
                  onPressed: _salvando ? null : _salvar,
                  child: Text(_salvando ? 'Salvando…' : 'Salvar perfil'),
                ),
              ),
            ],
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
    const SizedBox(height: 12),
    TextField(
      controller: _pix,
      decoration: const InputDecoration(
        labelText: 'Dados de pagamento (Pix)',
        hintText: 'Ex.: Pix (CPF): 123.456.789-00',
        helperText: 'Entram na cobrança pelo WhatsApp com a variável %pix%.',
      ),
      minLines: 1,
      maxLines: 3,
      inputFormatters: [LengthLimitingTextInputFormatter(300)],
    ),
  ];

  List<Widget> _identidadeVisual() {
    const titulo = TextStyle(fontWeight: FontWeight.w600);
    final apoio = TextStyle(color: corTextoSecundario);
    final logo = _empresa.imagem(_logo);
    final assinatura = _empresa.imagem(_assinatura);
    return [
      const RotuloSecao('Identidade visual'),
      const Text('Logo', style: titulo),
      Text('PNG, JPG ou WebP · até 5 MB.', style: apoio),
      if (logo != null) _Previa(logo, altura: 72, descricao: 'Prévia do logo'),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () => _escolherImagem(prefixoLogo),
        child: Text(logo != null ? 'Trocar imagem' : 'Escolher imagem'),
      ),
      const Divider(height: 32),
      const Text('Assinatura da empresa', style: titulo),
      Text('Envie uma imagem ou desenhe abaixo.', style: apoio),
      if (assinatura != null) _Previa(assinatura, altura: 64, descricao: 'Prévia da assinatura'),
      const SizedBox(height: 8),
      OutlinedButton(onPressed: () => _escolherImagem(prefixoAssinatura), child: const Text('Enviar imagem')),
      const SizedBox(height: 12),
      const Text('Desenhar assinatura', style: titulo),
      AcoesAssinatura(assinatura: _desenho, descricao: 'Área para desenhar a assinatura da empresa'),
      AreaAssinatura(
        assinatura: _desenho,
        descricao: 'Área para desenhar a assinatura da empresa',
        aoTravarRolagem: (travar) => setState(() {
          _desenhando = travar;
        }),
      ),
    ];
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
        child: emPapel(Image.file(arquivo, height: altura, semanticLabel: descricao)),
      ),
    );
  }
}
