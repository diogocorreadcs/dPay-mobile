import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../db/database.dart';
import '../db/recibos_repo.dart';
import '../models/recibo.dart';
import 'money.dart';
import 'recibo_pdf.dart';

/// Pagamento recebido no período, com o recibo a que pertence.
typedef Recebimento = ({String data, int valor, String forma, String observacao, Recibo recibo});

/// Relatório consolidado de um intervalo de datas (v1.2.0): o que entrou no caixa (pagamentos com data no
/// período) e os recibos com competência nos meses do período, com a situação atual de cada um.
class RelatorioPeriodo {
  RelatorioPeriodo({required this.inicio, required this.fim, required this.recebimentos, required this.recibos});

  final String inicio; // 'YYYY-MM-DD'
  final String fim;
  final List<Recebimento> recebimentos;
  final List<Recibo> recibos;

  int get recebido => recebimentos.fold(0, (s, p) => s + p.valor);
  int get contratado => recibos.fold(0, (s, r) => s + r.valorTotal);
  int get pagoDosRecibos => recibos.fold(0, (s, r) => s + r.valorPago);
  int get emAberto => recibos.fold(0, (s, r) => s + r.saldo);
  int get quitados => recibos.where((r) => r.quitado).length;
  int get parciais => recibos.where((r) => r.parcial).length;
  int get abertos => recibos.where((r) => !r.quitado && r.valorPago == 0).length;
}

/// Monta o relatório de [inicio] a [fim] (inclusive, 'YYYY-MM-DD').
Future<RelatorioPeriodo> consultarPeriodo(RecibosRepo repo, String inicio, String fim) async {
  if (inicio.compareTo(fim) > 0) throw DpayErro('A data inicial deve ser anterior ou igual à data final.');
  final todos = await repo.listar();
  final porId = {for (final r in todos) r.id: r};
  final rows = await repo.db.rawQuery(
    '''SELECT recibo_id, data_pagamento, valor, forma_pagamento, observacao FROM recibo_pagamentos
        WHERE data_pagamento BETWEEN ? AND ? ORDER BY data_pagamento, id''',
    [inicio, fim],
  );
  final de = DateTime.parse(inicio), ate = DateTime.parse(fim);
  final (primeiro, ultimo) = (de.year * 12 + de.month - 1, ate.year * 12 + ate.month - 1);
  return RelatorioPeriodo(
    inicio: inicio,
    fim: fim,
    recebimentos: [
      for (final row in rows)
        (
          data: row['data_pagamento'] as String,
          valor: row['valor'] as int,
          forma: row['forma_pagamento'] as String,
          observacao: row['observacao'] as String,
          recibo: porId[row['recibo_id']]!,
        ),
    ],
    recibos: [
      for (final r in todos.reversed) // mais antigos primeiro
        if (r.competencia >= primeiro && r.competencia <= ultimo) r,
    ],
  );
}

String situacaoRecibo(Recibo r) => r.quitado
    ? 'Pago'
    : r.parcial
    ? 'Parcial'
    : 'Em aberto';

String nomeArquivoPeriodo(RelatorioPeriodo r, String extensao) => 'relatorio_periodo_${r.inicio}_a_${r.fim}.$extensao';

/// CSV com ponto e vírgula e BOM (abre direto no Excel/Planilhas em português). Valores em reais com vírgula.
Uint8List gerarCsvPeriodo(RelatorioPeriodo r) {
  String reais(int c) => centsToMoneyInput(c);
  String campo(Object v) {
    final t = '$v';
    return t.contains(RegExp(r'[;"\n\r]')) ? '"${t.replaceAll('"', '""')}"' : t;
  }

  String linha(List<Object> campos) => campos.map(campo).join(';');
  final linhas = [
    linha(['Relatório do período', '${dataBr(r.inicio)} a ${dataBr(r.fim)}']),
    linha(['Recebido no período', reais(r.recebido)]),
    linha(['Contratado (recibos do período)', reais(r.contratado)]),
    linha(['Pago desses recibos', reais(r.pagoDosRecibos)]),
    linha(['Em aberto desses recibos', reais(r.emAberto)]),
    linha(['Recibos pagos / parciais / em aberto', '${r.quitados} / ${r.parciais} / ${r.abertos}']),
    '',
    'Recebimentos',
    linha(['Data', 'Recibo', 'Cliente', 'Aluno', 'Forma', 'Valor', 'Observação']),
    for (final p in r.recebimentos)
      linha([
        dataBr(p.data),
        p.recibo.codigo,
        p.recibo.clienteNome,
        p.recibo.parcelaNomeAluno ?? '',
        p.forma,
        reais(p.valor),
        p.observacao,
      ]),
    '',
    'Recibos do período',
    linha(['Recibo', 'Competência', 'Cliente', 'Aluno', 'Descrição', 'Total', 'Pago', 'Falta', 'Situação']),
    for (final x in r.recibos)
      linha([
        x.codigo,
        x.parcela ?? '',
        x.clienteNome,
        x.parcelaNomeAluno ?? '',
        x.descricao,
        reais(x.valorTotal),
        reais(x.valorPago),
        reais(x.saldo),
        situacaoRecibo(x),
      ]),
  ];
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('${linhas.join('\r\n')}\r\n')]);
}

/// PDF A4 com os totais, os recebimentos e os recibos do período.
Future<Uint8List> gerarPdfPeriodo(RelatorioPeriodo r, {String empresa = ''}) async {
  pw.Widget celula(String t, {bool cabecalho = false, bool direita = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: textoPdf(
      t,
      tamanho: cabecalho ? 7.5 : 8,
      cor: cabecalho ? pdfSecundario : pdfTexto,
      negrito: cabecalho,
      alinhar: direita ? pw.TextAlign.right : null,
    ),
  );
  pw.Widget tabela(List<String> titulos, List<List<String>> linhas, Map<int, pw.TableColumnWidth> larguras) => pw.Table(
    border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLinhaTabela)),
    columnWidths: larguras,
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: pdfFundoTabela),
        children: [for (final t in titulos) celula(t, cabecalho: true)],
      ),
      for (final l in linhas)
        pw.TableRow(
          children: [for (final (i, t) in l.indexed) celula(t, direita: i >= l.length - 3 && t.startsWith('R'))],
        ),
    ],
  );
  pw.Widget total(String rotulo, int valor, {PdfColor cor = pdfTexto}) => pw.Expanded(
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        textoPdf(rotulo, tamanho: 8, cor: pdfSecundario),
        textoPdf(formatCurrency(valor), tamanho: 13, negrito: true, cor: cor),
      ],
    ),
  );

  final documento = pw.Document(title: latin1Seguro('Relatório do período'));
  documento.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(15 * PdfPageFormat.mm),
      build: (context) => [
        if (empresa.isNotEmpty) textoPdf(empresa, tamanho: 9, cor: pdfSecundario),
        textoPdf('Relatório do período', tamanho: 18, negrito: true),
        textoPdf('${dataBr(r.inicio)} a ${dataBr(r.fim)}', tamanho: 10, cor: pdfSecundario),
        pw.SizedBox(height: 12),
        pw.Row(
          children: [
            total('Recebido no período', r.recebido, cor: pdfPago),
            total('Contratado', r.contratado),
            total('Em aberto', r.emAberto, cor: r.emAberto > 0 ? pdfPendente : pdfTexto),
          ],
        ),
        pw.SizedBox(height: 4),
        textoPdf(
          'Recibos com competência no período: ${r.recibos.length} (${r.quitados} pago(s), ${r.parciais} parcial(is), '
          '${r.abertos} em aberto). Recebido = pagamentos com data no período, de qualquer recibo.',
          tamanho: 8,
          cor: pdfSecundario,
        ),
        pw.SizedBox(height: 14),
        textoPdf('Recebimentos (${r.recebimentos.length})', tamanho: 11, negrito: true),
        pw.SizedBox(height: 4),
        tabela(
          ['Data', 'Recibo', 'Cliente', 'Forma', 'Valor'],
          [
            for (final p in r.recebimentos)
              [
                dataBr(p.data),
                p.recibo.codigo,
                p.observacao.isEmpty ? p.recibo.clienteNome : '${p.recibo.clienteNome}\n${p.observacao}',
                p.forma,
                formatCurrency(p.valor),
              ],
          ],
          const {
            0: pw.FixedColumnWidth(52),
            1: pw.FixedColumnWidth(66),
            2: pw.FlexColumnWidth(3),
            3: pw.FlexColumnWidth(1.6),
            4: pw.FlexColumnWidth(1.4),
          },
        ),
        pw.SizedBox(height: 14),
        textoPdf('Recibos do período (${r.recibos.length})', tamanho: 11, negrito: true),
        pw.SizedBox(height: 4),
        tabela(
          ['Recibo', 'Competência', 'Cliente', 'Total', 'Pago', 'Falta'],
          [
            for (final x in r.recibos)
              [
                '${x.codigo}\n${situacaoRecibo(x)}',
                x.parcela ?? '',
                x.clienteNome,
                formatCurrency(x.valorTotal),
                formatCurrency(x.valorPago),
                formatCurrency(x.saldo),
              ],
          ],
          const {
            0: pw.FixedColumnWidth(66),
            1: pw.FlexColumnWidth(1.6),
            2: pw.FlexColumnWidth(2.4),
            3: pw.FlexColumnWidth(1.2),
            4: pw.FlexColumnWidth(1.2),
            5: pw.FlexColumnWidth(1.2),
          },
        ),
      ],
    ),
  );
  return documento.save();
}
