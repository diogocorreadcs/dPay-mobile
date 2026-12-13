import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../db/clientes_repo.dart';
import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../db/recibos_repo.dart';
import '../models/empresa.dart';
import '../models/pagamento.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import '../shared/transport_description.dart';
import '../shared/validation.dart';
import '../theme.dart';
import '../widgets/pagina.dart';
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

  Future<void> _repetir() =>
      abrirEditorRecibo(context, recibos: widget.recibos, clientes: widget.clientes, repetirDe: widget.reciboId);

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
                      child: OutlinedButton(onPressed: _editar, child: const Text('Editar recibo')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(onPressed: _repetir, child: const Text('Repetir próximo mês')),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _Documento(
                  recibo: recibo,
                  pagamentos: pagamentos,
                  empresa: empresa,
                  logo: _empresa.imagem(empresa.logo),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A "folha" do recibo, na mesma ordem do PDF do desktop (skill recibo-pdf).
class _Documento extends StatelessWidget {
  const _Documento({required this.recibo, required this.pagamentos, required this.empresa, this.logo});
  final Recibo recibo;
  final List<Pagamento> pagamentos;
  final Empresa empresa;
  final File? logo;

  @override
  Widget build(BuildContext context) {
    final r = recibo;
    const secundario = TextStyle(color: corTextoSecundario);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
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
              child: Image.file(logo!, height: 56, semanticLabel: 'Logo da empresa'),
            ),
          Text(empresa.nomeExibicao, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (empresa.razaoSocial.isNotEmpty && empresa.nomeFantasia.isNotEmpty)
            Text(empresa.razaoSocial, style: secundario),
          if (empresa.cnpj.isNotEmpty)
            Text(
              'CNPJ: ${maskCnpj(empresa.cnpj)}',
              style: const TextStyle(color: corTextoSecundario, fontFeatures: numerosTabulares),
            ),
          if (empresa.telefone.isNotEmpty)
            Text(
              maskPhone(empresa.telefone),
              style: const TextStyle(color: corTextoSecundario, fontFeatures: numerosTabulares),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('RECIBO', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 2)),
              const Spacer(),
              Text(
                r.codigo,
                style: const TextStyle(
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
              style: const TextStyle(color: corTextoSecundario, fontSize: 12),
            ),
          ),
          const SizedBox(height: 16),

          const RotuloSecao('Extrato de pagamentos'),
          if (pagamentos.isEmpty) const Text('Nenhum pagamento discriminado.', style: secundario),
          for (final (i, p) in pagamentos.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(width: 24, child: Text('${i + 1}.', style: secundario)),
                  Expanded(child: Text('${dataBr(p.dataPagamento)} · ${p.formaPagamento}')),
                  Text(
                    formatCurrency(p.valor),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: numerosTabulares),
                  ),
                ],
              ),
            ),
          // Assinaturas da empresa e do cliente entram com a migração v4.
        ],
      ),
    );
  }
}
