import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../db/database.dart';
import '../models/relatorio.dart';
import 'money.dart';
import 'recibo_pdf.dart';
import 'transport_description.dart';
import 'validation.dart';

// Portes do saveCustomerReport e do saveAnnualTaxReport (pdfExportService do desktop).

const _verdeSuave = PdfColor.fromInt(0xFFE3F2EB);
const _neutro = PdfColor.fromInt(0xFFF6F9F7);
const _margem = pw.EdgeInsets.all(15 * PdfPageFormat.mm);

String nomeArquivoRelatorioClientes(DateTime agora) => 'relatorio_clientes_${carimboArquivo(agora)}.pdf';
String nomeArquivoRelatorioAlunos(DateTime agora) => 'relatorio_alunos_${carimboArquivo(agora)}.pdf';
String nomeArquivoIrpf(int ano, DateTime agora) => 'demonstrativo_irpf_${ano}_${carimboArquivo(agora)}.pdf';

/// A4 retrato: totais, legenda e, por cliente (ou por aluno), calendário de 12 meses, recibos e pagamentos filtrados.
Future<Uint8List> gerarRelatorioClientesPdf(RelatorioClientes r, {Uint8List? logo}) => pdfComImagens((imagem) {
  final f = r.filtros;
  final titulo = r.porAluno ? 'Relatório por aluno' : 'Relatório por cliente';
  final doc = pw.Document(title: latin1Seguro(titulo), author: 'dPay');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: _margem,
      build: (_) => [
        _cabecalho(
          imagem(logo),
          titulo,
          'Ano da parcela: ${f.anoParcela}',
          '${f.descricaoFiltros} · ${f.descricaoPeriodo}',
        ),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: _totalNf('Total contratado', r.contratado)),
            pw.SizedBox(width: 8),
            pw.Expanded(child: _totalNf('Pago no período', r.pagoNoPeriodo)),
            pw.SizedBox(width: 8),
            pw.Expanded(child: _totalNf('Em aberto', r.emAberto, pendente: true)),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          children: [
            for (final s in SituacaoMes.values) ...[
              pw.Container(width: 9, height: 9, color: _fundoMes(s)),
              pw.SizedBox(width: 4),
              textoPdf(_rotuloMes(s), tamanho: 8, cor: pdfSecundario),
              pw.SizedBox(width: 12),
            ],
          ],
        ),
        pw.SizedBox(height: 12),
        if (r.grupos.isEmpty) textoPdf('Nenhum recibo corresponde aos filtros selecionados.', cor: pdfSecundario),
        for (final g in r.grupos) ..._grupo(g),
      ],
    ),
  );
  return doc.save();
});

/// A4 paisagem, como o desktop: as 8 colunas do detalhamento não cabem em retrato.
Future<Uint8List> gerarDemonstrativoIrpfPdf(DemonstrativoIrpf d, {Uint8List? logo}) => pdfComImagens((imagem) {
  final doc = pw.Document(title: 'Demonstrativo anual para conferência do IRPF', author: 'dPay');
  final totalMeses = d.meses.fold(0, (s, m) => s + m.pagamentos);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: _margem,
      build: (_) => [
        _cabecalho(
          imagem(logo),
          'Demonstrativo anual para conferência do IRPF',
          'Ano-calendário ${d.ano}',
          '${d.clientes.length} clientes · ${d.recibos} recibos · Contratado e saldo pela referência da parcela; '
              'recebido pela data do pagamento',
        ),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: _totalNf('Total contratado no ano', d.contratado)),
            pw.SizedBox(width: 8),
            pw.Expanded(child: _totalNf('Total recebido no ano', d.recebido)),
            pw.SizedBox(width: 8),
            pw.Expanded(child: _totalNf('Saldo pendente atual', d.pendente, pendente: true)),
            pw.SizedBox(width: 8),
            pw.Expanded(child: _quadro('Clientes / recibos', '${d.clientes.length} / ${d.recibos}', const [])),
          ],
        ),
        pw.SizedBox(height: 14),
        textoPdf('Recebimentos por mês', negrito: true),
        pw.SizedBox(height: 6),
        _tabela(
          ['Mês', 'Recebido com NF', 'Recebido sem NF', 'Total recebido', 'Pagamentos'],
          [
            for (final m in d.meses)
              [
                mesesParcela[m.mes - 1],
                formatCurrency(m.recebido.comNf),
                formatCurrency(m.recebido.semNf),
                formatCurrency(m.recebido.total),
                '${m.pagamentos}',
              ],
          ],
          total: [
            'Total',
            formatCurrency(d.recebido.comNf),
            formatCurrency(d.recebido.semNf),
            formatCurrency(d.recebido.total),
            '$totalMeses',
          ],
          larguras: const [2, 2, 2, 2, 1],
        ),
        pw.SizedBox(height: 14),
        textoPdf('Detalhamento por cliente / pagador', negrito: true),
        pw.SizedBox(height: 6),
        if (d.clientes.isEmpty)
          textoPdf('Nenhum lançamento neste ano-calendário.', cor: pdfSecundario)
        else
          _tabela(
            [
              'Cliente',
              'CPF',
              'Recebido c/ NF',
              'Recebido s/ NF',
              'Contratado c/ NF',
              'Contratado s/ NF',
              'Recibos',
              'Pagamentos',
            ],
            [
              for (final c in d.clientes)
                [
                  c.nome,
                  c.cpf.isEmpty ? 'Não informado' : maskCpf(c.cpf),
                  formatCurrency(c.recebido.comNf),
                  formatCurrency(c.recebido.semNf),
                  formatCurrency(c.contratado.comNf),
                  formatCurrency(c.contratado.semNf),
                  '${c.recibos.length}',
                  '${c.pagamentos}',
                ],
            ],
            larguras: const [3, 2, 2, 2, 2, 2, 1, 1.3],
          ),
      ],
    ),
  );
  return doc.save();
});

/// O document-heading do desktop (marca, título, período e filtros), com a logo à direita.
pw.Widget _cabecalho(pw.ImageProvider? logo, String titulo, String periodo, String filtros) => pw.Container(
  margin: const pw.EdgeInsets.only(bottom: 12),
  padding: const pw.EdgeInsets.only(bottom: 10),
  decoration: const pw.BoxDecoration(
    border: pw.Border(bottom: pw.BorderSide(color: pdfBorda)),
  ),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            textoPdf('dPay · DEMONSTRATIVO LOCAL', tamanho: 8, cor: pdfPago, negrito: true),
            pw.SizedBox(height: 4),
            textoPdf(titulo, tamanho: 18, negrito: true),
            pw.SizedBox(height: 4),
            textoPdf(periodo, tamanho: 10),
            textoPdf(filtros, tamanho: 8, cor: pdfSecundario),
          ],
        ),
      ),
      if (logo != null) ...[
        pw.SizedBox(width: 12),
        pw.Container(
          width: 120,
          height: 48,
          alignment: pw.Alignment.topRight,
          child: pw.Image(logo, fit: pw.BoxFit.contain),
        ),
      ],
    ],
  ),
);

pw.Widget _quadro(String rotulo, String valor, List<String> linhas, {bool pendente = false}) => pw.Container(
  padding: const pw.EdgeInsets.all(8),
  decoration: pw.BoxDecoration(
    color: pendente ? pdfPendenteFundo : null,
    border: pw.Border.all(color: pdfBorda),
    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      textoPdf(rotulo, tamanho: 8, cor: pdfSecundario),
      pw.SizedBox(height: 4),
      textoPdf(valor, tamanho: 13, negrito: true, cor: pendente ? pdfPendente : pdfTexto),
      for (final l in linhas) textoPdf(l, tamanho: 8, cor: pdfSecundario),
    ],
  ),
);

/// summaryValueBreakdown do desktop: total com as linhas "Com nota fiscal" e "Sem nota fiscal".
pw.Widget _totalNf(String rotulo, TotaisNf t, {bool pendente = false}) => _quadro(rotulo, formatCurrency(t.total), [
  'Com nota fiscal ${formatCurrency(t.comNf)}',
  'Sem nota fiscal ${formatCurrency(t.semNf)}',
], pendente: pendente && t.total > 0);

PdfColor _fundoMes(SituacaoMes s) => switch (s) {
  SituacaoMes.quitado => _verdeSuave,
  SituacaoMes.pendente => pdfPendenteFundo,
  SituacaoMes.semRecibo => _neutro,
};

String _rotuloMes(SituacaoMes s) => switch (s) {
  SituacaoMes.quitado => 'Quitado',
  SituacaoMes.pendente => 'Pendente',
  SituacaoMes.semRecibo => 'Sem recibo',
};

List<pw.Widget> _grupo(GrupoCliente g) => [
  pw.SizedBox(height: 6),
  textoPdf(g.titulo, tamanho: 13, negrito: true),
  if (g.subtitulo.isNotEmpty) textoPdf(g.subtitulo, tamanho: 8, cor: pdfSecundario),
  pw.SizedBox(height: 6),
  // Cor e texto em cada mês: a situação continua legível impressa em preto e branco.
  pw.Row(
    children: [
      for (final (i, s) in g.meses.indexed)
        pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.symmetric(horizontal: 1),
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            decoration: pw.BoxDecoration(
              color: _fundoMes(s),
              border: pw.Border.all(color: pdfBorda, width: 0.5),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
            ),
            child: pw.Column(
              children: [
                textoPdf(mesesParcela[i].substring(0, 3), tamanho: 7, negrito: true),
                textoPdf(_rotuloMes(s), tamanho: 5.5, cor: pdfSecundario),
              ],
            ),
          ),
        ),
    ],
  ),
  for (final r in g.recibos) ..._recibo(r),
  pw.SizedBox(height: 8),
  pw.Divider(color: pdfBorda),
];

/// Widgets soltos (sem caixa em volta) para o MultiPage poder quebrar a página no meio dos pagamentos.
List<pw.Widget> _recibo(ReciboRelatorio r) {
  final quitado = r.falta == 0;
  return [
    pw.SizedBox(height: 10),
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: textoPdf(r.descricao, tamanho: 10, negrito: true)),
        textoPdf(
          quitado ? 'Quitado' : 'Saldo pendente',
          tamanho: 8,
          negrito: true,
          cor: quitado ? pdfPago : pdfPendente,
        ),
      ],
    ),
    textoPdf(
      'Parcela: ${mesesParcela[r.parcelaMes - 1]} de ${r.parcelaAno} · Emitido em ${dataBr(dataIso(r.criadoEm))} · '
      '${r.notaFiscal ? 'Nota fiscal emitida' : 'Sem nota fiscal'}',
      tamanho: 8,
      cor: pdfSecundario,
    ),
    pw.SizedBox(height: 3),
    textoPdf(
      'Contratado ${formatCurrency(r.valorTotal)}  ·  Pago ${formatCurrency(r.valorPago)}  ·  '
      'Falta ${formatCurrency(r.falta)}',
      tamanho: 9,
    ),
    pw.SizedBox(height: 4),
    if (r.pagamentosFiltrados.isEmpty)
      textoPdf('Sem pagamentos registrados no período.', tamanho: 8, cor: pdfSecundario)
    else
      _tabela(
        ['Data', 'Forma', 'Valor'],
        [
          for (final p in r.pagamentosFiltrados) [dataBr(p.dataPagamento), p.formaPagamento, formatCurrency(p.valor)],
        ],
        larguras: const [1, 2, 1],
      ),
  ];
}

/// Tabela com cabeçalho em fundo claro; a primeira coluna à esquerda e as demais à direita.
pw.Widget _tabela(
  List<String> cabecalho,
  List<List<String>> linhas, {
  List<String>? total,
  required List<double> larguras,
}) {
  pw.Widget celula(String texto, int coluna, {bool negrito = false, PdfColor cor = pdfTexto}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    child: textoPdf(
      texto,
      tamanho: 8,
      negrito: negrito,
      cor: cor,
      alinhar: coluna == 0 ? pw.TextAlign.left : pw.TextAlign.right,
    ),
  );
  return pw.Table(
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: pdfLinhaTabela),
      bottom: pw.BorderSide(color: pdfLinhaTabela),
    ),
    columnWidths: {for (final (i, l) in larguras.indexed) i: pw.FlexColumnWidth(l)},
    children: [
      pw.TableRow(
        repeat: true, // o cabeçalho se repete quando a tabela passa de página
        decoration: const pw.BoxDecoration(color: pdfFundoTabela),
        children: [for (final (i, t) in cabecalho.indexed) celula(t, i, negrito: true, cor: pdfSecundario)],
      ),
      for (final linha in linhas) pw.TableRow(children: [for (final (i, t) in linha.indexed) celula(t, i)]),
      if (total != null)
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: pdfFundoTabela),
          children: [for (final (i, t) in total.indexed) celula(t, i, negrito: true)],
        ),
    ],
  );
}
