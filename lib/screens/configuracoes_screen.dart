import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../db/backup.dart';
import '../db/database.dart';
import '../models/recibo.dart';
import '../shared/atualizacao.dart';
import '../shared/cobranca.dart';
import '../shared/preferencias.dart';
import '../shared/suporte.dart';
import '../theme.dart';
import '../widgets/pagina.dart';
import '../widgets/sobre_app.dart';

/// Aba Configurações: aparência, mensagem de cobrança, backup e restauração, avisos de atualização,
/// ajuda (manual e suporte) e versão do app.
class ConfiguracoesScreen extends StatefulWidget {
  const ConfiguracoesScreen({super.key, required this.db, required this.aoTrocarBanco});
  final Database db;

  /// Recebe a conexão nova depois de uma restauração (ou a reaberta depois de uma falha).
  final ValueChanged<Database> aoTrocarBanco;

  @override
  State<ConfiguracoesScreen> createState() => _ConfiguracoesScreenState();
}

class _ConfiguracoesScreenState extends State<ConfiguracoesScreen> {
  late Future<DateTime?> _ultimo = ultimoBackup(widget.db);
  late Future<bool> _notificacoes = notificacoesPermitidas();
  late final _modelo = TextEditingController(text: modeloCobranca);
  bool _ocupado = false;

  @override
  void dispose() {
    _modelo.dispose();
    super.dispose();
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

  Future<void> _salvarModelo({bool padrao = false}) async {
    if (padrao) _modelo.text = modeloCobrancaPadrao;
    await salvarModeloCobranca(_modelo.text);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(padrao ? 'Mensagem padrão restaurada.' : 'Mensagem de cobrança salva.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const Cabecalho(
              secao: 'CONFIGURAÇÕES',
              titulo: 'Configurações',
              descricao: 'Preferências, mensagens, backup e ajuda.',
            ),
            Superficie(
              children: [
                const RotuloSecao('Aparência'),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.light_mode_outlined), label: Text('Claro')),
                    ButtonSegment(value: true, icon: Icon(Icons.dark_mode_outlined), label: Text('Escuro')),
                  ],
                  selected: {temaEscuro},
                  onSelectionChanged: (s) => trocarTema(s.first),
                ),
              ],
            ),
            Superficie(children: _cobranca()),
            Superficie(
              children: [
                const RotuloSecao('Backup e restauração'),
                Text(
                  'O arquivo inclui o banco de dados e as imagens da empresa.',
                  style: TextStyle(color: corTextoSecundario),
                ),
                const SizedBox(height: 8),
                FutureBuilder(future: _ultimo, builder: (context, snap) => _status(snap)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _ocupado ? null : () => _executar(_exportar),
                  icon: const Icon(Icons.backup_outlined),
                  label: const Text('Exportar backup'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _ocupado ? null : () => _executar(_restaurar),
                  child: const Text('Restaurar backup'),
                ),
              ],
            ),
            Superficie(
              children: [
                const RotuloSecao('Avisos de atualização'),
                Text(
                  'Às 10h, 15h e 19h, com Wi-Fi, o app confere se há versão nova e avisa por notificação. '
                  'Em dados móveis ou sem internet a verificação fica para o próximo horário.',
                  style: TextStyle(color: corTextoSecundario),
                ),
                FutureBuilder<bool>(
                  future: _notificacoes,
                  builder: (context, snap) => snap.data == false
                      ? Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await pedirNotificacoes();
                              if (!mounted) return;
                              setState(() {
                                _notificacoes = notificacoesPermitidas();
                              });
                            },
                            icon: const Icon(Icons.notifications_active_outlined),
                            label: const Text('Permitir notificações'),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
            Superficie(
              children: [
                const RotuloSecao('Ajuda'),
                FilledButton.icon(
                  onPressed: () => contatarSuporte(context),
                  icon: const Icon(Icons.support_agent),
                  label: const Text('Contatar suporte'),
                ),
                const SizedBox(height: 4),
                Text(
                  'Abre o WhatsApp do suporte com uma mensagem pronta.',
                  style: TextStyle(color: corTextoSecundario, fontSize: 12),
                ),
              ],
            ),
            const SobreApp(),
          ],
        ),
      ),
    );
  }

  List<Widget> _cobranca() {
    final exemplo = mensagemCobranca(_modelo.text, reciboExemplo, 'Van Escolar Sol', hoje: DateTime(2026, 3, 13));
    return [
      Row(
        children: [
          const Expanded(child: RotuloSecao('Mensagem de cobrança (WhatsApp)')),
          IconButton(
            tooltip: 'Variáveis da mensagem',
            onPressed: () => mostrarAjudaVariaveis(context),
            icon: Icon(Icons.help_outline, color: corPrimaria),
          ),
        ],
      ),
      Text(
        'Usada no botão "Cobrar" dos recibos com saldo. Toque no ? para ver as variáveis, como %falta% e %mes%.',
        style: TextStyle(color: corTextoSecundario),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _modelo,
        minLines: 4,
        maxLines: 10,
        maxLength: 1000,
        decoration: const InputDecoration(labelText: 'Modelo da mensagem'),
        onChanged: (_) => setState(() {}),
      ),
      const RotuloSecao('Prévia com dados de exemplo'),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: corVerdeSuave, borderRadius: BorderRadius.circular(6)),
        child: Text(exemplo, style: TextStyle(color: corVerdeEscuro)),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(onPressed: () => _salvarModelo(padrao: true), child: const Text('Restaurar padrão')),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: _modelo.text == modeloCobranca ? null : _salvarModelo,
              child: const Text('Salvar mensagem'),
            ),
          ),
        ],
      ),
    ];
  }

  /// Verde até 7 dias, âmbar até 30 e vermelho depois (ou sem nenhum backup), como o aviso da lista.
  Widget _status(AsyncSnapshot<DateTime?> snap) {
    if (snap.hasError) return Text(mensagemErro(snap.error!), style: TextStyle(color: corErro));
    if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 20);
    final ultimo = snap.data;
    if (ultimo == null) {
      return Text(
        'Nenhum backup exportado ainda.',
        style: TextStyle(color: corErro, fontWeight: FontWeight.w600),
      );
    }
    final dias = DateTime.now().difference(ultimo).inDays;
    final hora = '${ultimo.hour.toString().padLeft(2, '0')}:${ultimo.minute.toString().padLeft(2, '0')}';
    final cor = dias > diasAlertaBackup ? corErro : (dias > diasLembreteBackup ? corPendente : corPago);
    return Text(
      'Último backup exportado em ${dataBr(dataIso(ultimo))} $hora · ${haDias(dias)}',
      style: TextStyle(color: cor, fontWeight: FontWeight.w600),
    );
  }
}

/// Recibo fictício da prévia e da ajuda das variáveis.
final reciboExemplo = Recibo(
  id: 12,
  clienteId: 1,
  clienteNome: 'Marta Lima',
  clienteCpf: '',
  clienteTelefone: '',
  clienteEndereco: '',
  descricao: 'Transporte escolar',
  valorTotal: 35000,
  valorPago: 15000,
  criadoEm: '2026-03-01T12:00:00.000Z',
  notaFiscal: false,
  parcelaArtigo: 'da',
  parcelaNomeAluno: 'Lia',
  parcelaMes: 3,
  parcelaAno: 2026,
  empresaAssinou: false,
  empresaAssinadaEm: null,
  clienteAssinou: false,
  clienteAssinadoEm: null,
  assinaturaCliente: null,
);

/// Guia das variáveis do modelo de cobrança, com exemplos.
Future<void> mostrarAjudaVariaveis(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Variáveis da mensagem'),
    content: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Escreva a variável com os sinais de % e ela vira o dado do recibo na hora de enviar.',
            style: TextStyle(color: corTextoSecundario),
          ),
          const SizedBox(height: 12),
          for (final (nome, descricao, exemplo) in variaveisCobranca)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$nome\n',
                      style: TextStyle(color: corPrimaria, fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: '$descricao · ex.: '),
                    TextSpan(
                      text: exemplo,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 24),
          const Text('Exemplos', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final modelo in const [
            'Oi, %primeiro_nome%! A parcela de %mes% da %aluno% está em aberto: falta %falta%.',
            'Bom dia! Segue o saldo do %recibo% (%competencia%): pago %pago% de %total%.',
            'Lembrete de %data%: o vencimento de %mes%/%ano% ainda tem %falta% pendente. %empresa%',
          ]) ...[
            Text(modelo, style: TextStyle(color: corTextoSecundario, fontSize: 12)),
            Text('→ ${mensagemCobranca(modelo, reciboExemplo, 'Van Escolar Sol', hoje: DateTime(2026, 3, 13))}'),
            const SizedBox(height: 8),
          ],
          Text(
            'Recibos antigos sem parcela usam o mês em que foram criados. Variável escrita errado fica como está.',
            style: TextStyle(color: corTextoSecundario, fontSize: 12),
          ),
        ],
      ),
    ),
    actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Entendi'))],
  ),
);
