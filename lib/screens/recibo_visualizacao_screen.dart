import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../db/clientes_repo.dart';
import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../db/recibos_repo.dart';
import '../models/empresa.dart';
import '../models/pagamento.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import '../shared/recibo_pdf.dart';
import '../shared/transport_description.dart';
import '../shared/validation.dart';
import '../shared/whatsapp.dart';
import '../theme.dart';
import '../shared/cobranca.dart';
import '../shared/preferencias.dart';
import '../widgets/pagamento_rapido.dart';
import '../widgets/assinatura.dart';
import '../widgets/links.dart';
import '../widgets/pagina.dart';
import '../widgets/pdf_acoes.dart';
import 'recibo_editor_screen.dart';

/// Visualização somente leitura do recibo (ReceiptViewPage do desktop). Base do PDF.
class ReciboVisualizacaoScreen extends StatefulWidget {
  const ReciboVisualizacaoScreen({super.key, required this.recibos, required this.clientes, required this.reciboId});
  final RecibosRepo recibos;
  final ClientesRepo clientes;
  final int reciboId;

  @override
  State<ReciboVisualizacaoScreen> createState() => _ReciboVisualizacaoScreenState();
}

class _ReciboVisualizacaoScreenState extends State<ReciboVisualizacaoScreen> {
  late final _empresa = EmpresaRepo(widget.recibos.db);
  late Future<(Recibo?, List<Pagamento>, Empresa)> _dados = _buscar();

  Future<(Recibo?, List<Pagamento>, Empresa)> _buscar() async => (
    await widget.recibos.buscar(widget.reciboId),
    await widget.recibos.pagamentos(widget.reciboId),
    await _empresa.obter(),
  );

  Future<void> _editar() async {
    final salvo = await abrirEditorRecibo(
      context,
      recibos: widget.recibos,
      clientes: widget.clientes,
      reciboId: widget.reciboId,
    );
    if (salvo && mounted) {
      setState(() {
        _dados = _buscar();
      });
    }
  }

  bool _ocupado = false;

  /// Marca ou desmarca uma assinatura. Ao marcar o cliente, abre a folha para ele desenhar.
  Future<void> _registrar(Recibo recibo, ParteAssinatura parte, bool assinado) async {
    final avisos = ScaffoldMessenger.of(context);
    Uint8List? png;
    if (parte == ParteAssinatura.cliente && assinado) {
      final escolha = await showModalBottomSheet<({Uint8List? png})>(
        context: context,
        isScrollControlled: true,
        enableDrag: false, // arrastar para baixo atrapalharia o traço
        builder: (_) => _FolhaAssinaturaCliente(nome: recibo.clienteNome),
      );
      if (escolha == null || !mounted) return;
      png = escolha.png;
    }
    setState(() {
      _ocupado = true;
    });
    try {
      final imagem = png == null ? null : await _empresa.guardarImagem(prefixoAssinaturaCliente(recibo.id), 'png', png);
      await widget.recibos.registrarAssinatura(recibo.id, parte, assinado, imagemCliente: imagem);
      final quem = parte == ParteAssinatura.empresa ? 'da empresa' : 'do cliente';
      avisos
        ..removeCurrentSnackBar() // marcar e desmarcar em sequência: o aviso novo substitui o anterior
        ..showSnackBar(SnackBar(content: Text('Assinatura $quem ${assinado ? 'registrada' : 'desmarcada'}.')));
    } catch (e) {
      avisos
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(mensagemErro(e))));
    }
    if (mounted) {
      setState(() {
        _ocupado = false;
        _dados = _buscar();
      });
    }
  }

  /// PDF do recibo com as imagens que estiverem disponíveis.
  Future<Uint8List> _gerarPdf(Recibo r, List<Pagamento> pagamentos, Empresa empresa) async {
    Uint8List? ler(String? nome) => _empresa.imagem(nome)?.readAsBytesSync();
    return gerarReciboPdf(
      recibo: r,
      pagamentos: pagamentos,
      empresa: empresa,
      logo: await logoDoPdf(_empresa, empresa),
      assinaturaEmpresa: r.empresaAssinou ? ler(empresa.assinatura) : null,
      assinaturaCliente: r.clienteAssinou ? ler(r.assinaturaCliente) : null,
    );
  }

  /// Receber (quitar ou parcial), cobrar com o modelo de Configurações e o resumo no WhatsApp do cliente
  /// (o PDF vai pelo "Compartilhar PDF").
  Widget _whatsapp(Recibo r, Empresa empresa) {
    final assinatura = empresa.nomeFantasia.isNotEmpty ? empresa.nomeFantasia : empresa.razaoSocial;
    final link = linkWhatsApp(r.clienteTelefone, mensagemReciboWhatsApp(r, assinatura));
    final cobranca = linkWhatsApp(r.clienteTelefone, mensagemCobranca(modeloCobranca, r, assinatura, pix: empresa.pix));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!r.quitado) ...[
            FilledButton.icon(
              onPressed: r.bloqueado
                  ? null
                  : () async {
                      if (await receberPagamento(context, widget.recibos, r) && mounted) {
                        setState(() {
                          _dados = _buscar();
                        });
                      }
                    },
              icon: const Icon(Icons.payments_outlined),
              label: const Text('Receber pagamento'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: cobranca == null ? null : () => abrirLink(context, cobranca),
              icon: const Icon(Icons.chat_outlined),
              label: const Text('Cobrar no WhatsApp'),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton(
            onPressed: link == null ? null : () => abrirLink(context, link),
            child: Text(
              link == null ? 'WhatsApp: cadastre o telefone do cliente com DDD' : 'Enviar resumo no WhatsApp',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _repetir() =>
      abrirEditorRecibo(context, recibos: widget.recibos, clientes: widget.clientes, repetirDe: widget.reciboId);

  Future<void> _duplicar() =>
      abrirEditorRecibo(context, recibos: widget.recibos, clientes: widget.clientes, duplicarDe: widget.reciboId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder<(Recibo?, List<Pagamento>, Empresa)>(
        future: _dados,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text(mensagemErro(snap.error!), textAlign: TextAlign.center));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (recibo, pagamentos, empresa) = snap.data!;
          if (recibo == null) return const Center(child: Text('Este recibo não foi encontrado.'));
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Cabecalho(
                secao: 'VISUALIZAÇÃO',
                titulo: 'Recibo ${recibo.id.toString().padLeft(5, '0')}',
                descricao: 'Prévia do documento que será exportado em PDF.',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: recibo.bloqueado ? null : _editar,
                        child: Text(recibo.bloqueado ? 'Bloqueado por assinatura' : 'Editar recibo'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(onPressed: _repetir, child: const Text('Repetir próximo mês')),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: OutlinedButton.icon(
                  onPressed: _duplicar,
                  icon: const Icon(Icons.copy_outlined),
                  label: const Text('Duplicar recibo'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: BotoesPdf(
                  gerar: () => _gerarPdf(recibo, pagamentos, empresa),
                  nome: () => nomeArquivoPdf(recibo.clienteNome, DateTime.now()),
                  titulo: 'Salvar PDF do recibo',
                  assunto: recibo.codigo,
                ),
              ),
              _whatsapp(recibo, empresa),
              _assinaturas(recibo),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _Documento(
                  recibo: recibo,
                  pagamentos: pagamentos,
                  empresa: empresa,
                  logo: _empresa.imagem(empresa.logo),
                  // Como no desktop, a assinatura da empresa é a atual do perfil.
                  assinaturaEmpresa: recibo.empresaAssinou ? _empresa.imagem(empresa.assinatura) : null,
                  assinaturaCliente: recibo.clienteAssinou ? _empresa.imagem(recibo.assinaturaCliente) : null,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _assinaturas(Recibo recibo) {
    Widget opcao(String rotulo, ParteAssinatura parte, bool assinado, String? data) => CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: assinado,
      onChanged: _ocupado ? null : (v) => _registrar(recibo, parte, v ?? false),
      title: Text(rotulo),
      subtitle: Text(
        assinado ? 'Assinatura registrada${data == null ? '' : ' em ${dataBr(data.substring(0, 10))}'}' : 'Pendente',
        style: TextStyle(color: assinado ? corPago : corTextoSecundario),
      ),
    );
    // Material (e não DecoratedBox) por baixo: o toque das caixas de marcar precisa aparecer.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: corSuperficie,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: corBorda),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const RotuloSecao('Assinaturas deste recibo'),
              Text(
                recibo.bloqueado
                    ? 'Edição bloqueada para preservar a integridade do recibo. Desmarque todas as assinaturas '
                          'registradas abaixo para liberar a edição.'
                    : 'Nenhuma assinatura registrada: a edição está liberada. Ao marcar a assinatura da empresa ou '
                          'do cliente, o recibo ficará bloqueado até desmarcar todas.',
                style: TextStyle(color: recibo.bloqueado ? corPendente : corTextoSecundario),
              ),
              opcao('Empresa assinou', ParteAssinatura.empresa, recibo.empresaAssinou, recibo.empresaAssinadaEm),
              opcao('Cliente assinou', ParteAssinatura.cliente, recibo.clienteAssinou, recibo.clienteAssinadoEm),
            ],
          ),
        ),
      ),
    );
  }
}

/// Folha aberta ao marcar "Cliente assinou": o cliente desenha, ou o registro é feito sem desenho.
/// Devolve null se cancelar; senão o PNG desenhado (ou null para "Registrar sem desenho").
class _FolhaAssinaturaCliente extends StatefulWidget {
  const _FolhaAssinaturaCliente({required this.nome});
  final String nome;

  @override
  State<_FolhaAssinaturaCliente> createState() => _FolhaAssinaturaClienteState();
}

class _FolhaAssinaturaClienteState extends State<_FolhaAssinaturaCliente> {
  final _desenho = AssinaturaDesenhada();
  bool _gerando = false;

  @override
  void dispose() {
    _desenho.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    setState(() {
      _gerando = true;
    });
    final png = await _desenho.png();
    if (mounted) Navigator.pop(context, (png: png));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const RotuloSecao('Assinatura do cliente'),
            Text(widget.nome, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            Text('Desenhe a assinatura abaixo.', style: TextStyle(color: corTextoSecundario)),
            AcoesAssinatura(assinatura: _desenho, descricao: 'Área para o cliente assinar'),
            AreaAssinatura(assinatura: _desenho, descricao: 'Área para o cliente assinar'),
            const SizedBox(height: 16),
            ListenableBuilder(
              listenable: _desenho,
              builder: (context, _) => FilledButton(
                onPressed: _desenho.vazia || _gerando ? null : _salvar,
                child: const Text('Salvar assinatura'),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _gerando ? null : () => Navigator.pop(context, (png: null)),
              child: const Text('Registrar sem desenho'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A "folha" do recibo, na mesma ordem do PDF do desktop (skill recibo-pdf).
class _Documento extends StatelessWidget {
  const _Documento({
    required this.recibo,
    required this.pagamentos,
    required this.empresa,
    this.logo,
    this.assinaturaEmpresa,
    this.assinaturaCliente,
  });
  final Recibo recibo;
  final List<Pagamento> pagamentos;
  final Empresa empresa;
  final File? logo;
  final File? assinaturaEmpresa;
  final File? assinaturaCliente;

  @override
  Widget build(BuildContext context) {
    final r = recibo;
    final secundario = TextStyle(color: corTextoSecundario);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: corSuperficie,
        border: Border.all(color: corBorda),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cabeçalho da empresa, como o receipt-company do desktop.
          if (logo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: emPapel(Image.file(logo!, height: 56, semanticLabel: 'Logo da empresa')),
            ),
          Text(empresa.nomeExibicao, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (empresa.razaoSocial.isNotEmpty && empresa.nomeFantasia.isNotEmpty)
            Text(empresa.razaoSocial, style: secundario),
          if (empresa.cnpj.isNotEmpty)
            Text(
              'CNPJ: ${maskCnpj(empresa.cnpj)}',
              style: TextStyle(color: corTextoSecundario, fontFeatures: numerosTabulares),
            ),
          if (empresa.telefone.isNotEmpty)
            Text(
              maskPhone(empresa.telefone),
              style: TextStyle(color: corTextoSecundario, fontFeatures: numerosTabulares),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('RECIBO', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 2)),
              const Spacer(),
              Text(
                r.codigo,
                style: TextStyle(
                  color: corTextoSecundario,
                  fontWeight: FontWeight.w600,
                  fontFeatures: numerosTabulares,
                ),
              ),
            ],
          ),
          const Divider(height: 28),

          const RotuloSecao('Recibo para'),
          Text(r.clienteNome, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (r.clienteTelefone.isNotEmpty) Text(maskPhone(r.clienteTelefone), style: secundario),
          if (r.clienteCpf.isNotEmpty) Text('CPF ${maskCpf(r.clienteCpf)}', style: secundario),
          if (r.clienteEndereco.isNotEmpty) Text(r.clienteEndereco, style: secundario),
          const SizedBox(height: 16),

          const RotuloSecao('Descrição'),
          Text(r.descricao),
          const SizedBox(height: 8),
          if (r.parcela != null) Text('Parcela: ${r.parcela}', style: secundario),
          Text(
            r.notaFiscal ? 'Nota fiscal emitida' : 'Sem nota fiscal',
            style: TextStyle(color: r.notaFiscal ? corPago : corTextoSecundario),
          ),
          const SizedBox(height: 16),

          Text(
            r.quitado ? 'Quitado' : 'Saldo pendente',
            style: TextStyle(color: r.quitado ? corPago : corPendente, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          ResumoFinanceiro(total: r.valorTotal, pago: r.valorPago),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Criado em ${dataPorExtenso(DateTime.parse(r.criadoEm).toLocal())}',
              style: TextStyle(color: corTextoSecundario, fontSize: 12),
            ),
          ),
          const SizedBox(height: 16),

          const RotuloSecao('Extrato de pagamentos'),
          if (pagamentos.isEmpty) Text('Nenhum pagamento discriminado.', style: secundario),
          for (final (i, p) in pagamentos.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(width: 24, child: Text('${i + 1}.', style: secundario)),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: '${dataBr(p.dataPagamento)} · ${p.formaPagamento}',
                        children: [if (p.observacao.isNotEmpty) TextSpan(text: '\n${p.observacao}', style: secundario)],
                      ),
                    ),
                  ),
                  Text(
                    formatCurrency(p.valor),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: numerosTabulares),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _BlocoAssinatura(
                  imagem: assinaturaEmpresa,
                  nome: empresa.nomeExibicao,
                  assinada: r.empresaAssinou,
                  data: r.empresaAssinadaEm,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _BlocoAssinatura(
                  imagem: assinaturaCliente,
                  nome: r.clienteNome,
                  assinada: r.clienteAssinou,
                  data: r.clienteAssinadoEm,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Imagem, linha, nome e situação da assinatura (SignatureBlock do desktop).
class _BlocoAssinatura extends StatelessWidget {
  const _BlocoAssinatura({required this.imagem, required this.nome, required this.assinada, required this.data});
  final File? imagem;
  final String nome;
  final bool assinada;
  final String? data;

  @override
  Widget build(BuildContext context) {
    final pequeno = TextStyle(color: corTextoSecundario, fontSize: 12);
    return Column(
      children: [
        SizedBox(
          height: 56,
          child: imagem == null ? null : emPapel(Image.file(imagem!, semanticLabel: 'Assinatura: $nome')),
        ),
        Divider(height: 1, color: corTexto),
        const SizedBox(height: 4),
        Text(
          nome,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text('Assinatura ${assinada ? 'assinada' : 'pendente'}', style: pequeno),
        if (data != null) Text('Registrada em ${dataBr(data!.substring(0, 10))}', style: pequeno),
      ],
    );
  }
}
