import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../db/database.dart';
import '../models/empresa.dart';
import '../models/pagamento.dart';
import '../models/recibo.dart';
import 'money.dart';
import 'transport_description.dart';
import 'validation.dart';

// Paleta do renderHtml do receiptPdfService do desktop.
const pdfTexto = PdfColor.fromInt(0xFF13221B);
const pdfSecundario = PdfColor.fromInt(0xFF4B6156);
const pdfPago = PdfColor.fromInt(0xFF146B43);
const pdfPendente = PdfColor.fromInt(0xFF8A5600);
const pdfPendenteFundo = PdfColor.fromInt(0xFFFEF3C7);
const pdfBorda = PdfColor.fromInt(0xFFDCE5DF);
const pdfLinhaTabela = PdfColor.fromInt(0xFFE8EEE9);
const pdfFundoTabela = PdfColor.fromInt(0xFFF6F9F7);
const _linhaAssinatura = PdfColor.fromInt(0xFF83948A);

/// A Helvetica padrão do PDF (sem fonte embutida no APK) só tem o Latin-1, que cobre os acentos do
/// português. O que passar disso (emoji, "—", letras de outros alfabetos) vira "?".
String latin1Seguro(String texto) => String.fromCharCodes(texto.runes.map((r) => r <= 0xFF ? r : 0x3F));

/// `AAAAMMDDHHmmss`, o timestamp() dos nomes de arquivo do desktop.
String carimboArquivo(DateTime agora) => [
  agora.year,
  agora.month,
  agora.day,
  agora.hour,
  agora.minute,
  agora.second,
].map((n) => n.toString().padLeft(2, '0')).join();

/// `recibo_<cliente>_<AAAAMMDDHHmmss>.pdf`, como o createFileName do desktop.
String nomeArquivoPdf(String cliente, DateTime agora) {
  final semAcento = cliente.split('').map((c) {
    final base = acentos[c.toLowerCase()];
    if (base == null) return c;
    return c == c.toLowerCase() ? base : base.toUpperCase();
  }).join();
  var nome = semAcento.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  if (nome.length > 60) nome = nome.substring(0, 60);
  if (nome.isEmpty) nome = 'cliente';
  return 'recibo_${nome}_${carimboArquivo(agora)}.pdf';
}

/// PDF A4 do recibo, na ordem do renderHtml do desktop. As imagens são opcionais: a que não puder
/// ser lida é deixada de fora, e o recibo sai mesmo assim.
Future<Uint8List> gerarReciboPdf({
  required Recibo recibo,
  required List<Pagamento> pagamentos,
  required Empresa empresa,
  Uint8List? logo,
  Uint8List? assinaturaEmpresa,
  Uint8List? assinaturaCliente,
}) {
  return pdfComImagens((imagem) {
    final documento = pw.Document(title: latin1Seguro(recibo.codigo), author: latin1Seguro(empresa.nomeExibicao));
    documento.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(15 * PdfPageFormat.mm),
        build: (context) =>
            _conteudo(recibo, pagamentos, empresa, imagem(logo), imagem(assinaturaEmpresa), imagem(assinaturaCliente)),
      ),
    );
    return documento.save();
  });
}

/// Monta o PDF com as imagens que puderem ser lidas: formato desconhecido fica de fora, e uma imagem com
/// cabeçalho válido mas corrompida (que só falha ao montar) faz o PDF sair de novo sem nenhuma imagem.
Future<Uint8List> pdfComImagens(
  Future<Uint8List> Function(pw.ImageProvider? Function(Uint8List?) imagem) montar,
) async {
  pw.ImageProvider? ler(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return pw.MemoryImage(bytes); // lê o cabeçalho e recusa formato desconhecido
    } catch (_) {
      return null;
    }
  }

  try {
    return await montar(ler);
  } catch (_) {
    return montar((_) => null);
  }
}

/// Texto do PDF, sempre passado por [latin1Seguro].
pw.Widget textoPdf(
  String texto, {
  double tamanho = 11,
  PdfColor cor = pdfTexto,
  bool negrito = false,
  pw.TextAlign? alinhar,
}) => pw.Text(
  latin1Seguro(texto),
  textAlign: alinhar,
  style: pw.TextStyle(fontSize: tamanho, color: cor, fontWeight: negrito ? pw.FontWeight.bold : null),
);

List<pw.Widget> _conteudo(
  Recibo r,
  List<Pagamento> pagamentos,
  Empresa empresa,
  pw.ImageProvider? logo,
  pw.ImageProvider? assinaturaEmpresa,
  pw.ImageProvider? assinaturaCliente,
) {
  pw.Widget apoio(String texto, {pw.TextAlign? alinhar}) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 4),
    child: textoPdf(texto, tamanho: 9, cor: pdfSecundario, alinhar: alinhar),
  );

  return [
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              textoPdf('RECIBO PARA', tamanho: 8, cor: pdfSecundario, negrito: true),
              pw.SizedBox(height: 8),
              textoPdf(r.clienteNome, tamanho: 19, negrito: true),
              if (r.clienteCpf.isNotEmpty) apoio('CPF: ${maskCpf(r.clienteCpf)}'),
              if (r.clienteTelefone.isNotEmpty) apoio(maskPhone(r.clienteTelefone)),
              if (r.clienteEndereco.isNotEmpty) apoio(r.clienteEndereco),
            ],
          ),
        ),
        pw.SizedBox(width: 24),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              if (logo != null) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 9), child: logoPdf(logo)),
              textoPdf(empresa.nomeExibicao, tamanho: 12, negrito: true, alinhar: pw.TextAlign.right),
              if (empresa.razaoSocial.isNotEmpty && empresa.nomeFantasia.isNotEmpty)
                apoio(empresa.razaoSocial, alinhar: pw.TextAlign.right),
              if (empresa.cnpj.isNotEmpty) apoio('CNPJ: ${maskCnpj(empresa.cnpj)}'),
              if (empresa.telefone.isNotEmpty) apoio(maskPhone(empresa.telefone)),
            ],
          ),
        ),
      ],
    ),
    pw.SizedBox(height: 20),
    pw.Row(
      children: [
        pw.Expanded(child: _valor('Total', r.valorTotal)),
        pw.SizedBox(width: 10),
        pw.Expanded(child: _valor('Pago', r.valorPago)),
        pw.SizedBox(width: 10),
        pw.Expanded(child: _valor('Falta', r.saldo, pendente: r.saldo > 0)),
      ],
    ),
    pw.SizedBox(height: 10),
    textoPdf(
      'Situação financeira: ${r.quitado ? 'Quitado' : 'Saldo pendente'}',
      tamanho: 9,
      negrito: true,
      cor: r.quitado ? pdfPago : pdfPendente,
    ),
    apoio('Nota fiscal: ${r.notaFiscal ? 'Emitida' : 'Não emitida'}'),
    if (r.parcela != null) apoio('Parcela: ${r.parcela}'),
    pw.Align(
      alignment: pw.Alignment.centerRight,
      child: apoio('Criado em ${dataPorExtenso(DateTime.parse(r.criadoEm).toLocal())}'),
    ),
    pw.SizedBox(height: 19),
    textoPdf('Extrato de pagamentos', negrito: true),
    pw.SizedBox(height: 9),
    _extrato(pagamentos),
    pw.SizedBox(height: 19),
    textoPdf('Descrição', negrito: true),
    pw.SizedBox(height: 9),
    textoPdf(r.descricao),
    pw.SizedBox(height: 27),
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        pw.Expanded(child: _assinatura(assinaturaEmpresa, empresa.nomeExibicao, r.empresaAssinou, r.empresaAssinadaEm)),
        pw.SizedBox(width: 28),
        pw.Expanded(child: _assinatura(assinaturaCliente, r.clienteNome, r.clienteAssinou, r.clienteAssinadoEm)),
      ],
    ),
  ];
}

pw.Widget _valor(String rotulo, int centavos, {bool pendente = false}) => pw.Container(
  padding: const pw.EdgeInsets.all(10),
  decoration: pw.BoxDecoration(
    color: pendente ? pdfPendenteFundo : null,
    border: pw.Border.all(color: pdfBorda),
    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      textoPdf(rotulo, tamanho: 8, cor: pdfSecundario),
      pw.SizedBox(height: 6),
      textoPdf(formatCurrency(centavos), tamanho: 13, negrito: true, cor: pendente ? pdfPendente : pdfTexto),
    ],
  ),
);

pw.Widget _extrato(List<Pagamento> pagamentos) {
  pw.Widget celula(String texto, {bool cabecalho = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    child: textoPdf(texto, tamanho: cabecalho ? 8 : 9, cor: cabecalho ? pdfSecundario : pdfTexto, negrito: cabecalho),
  );
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Table(
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLinhaTabela)),
        columnWidths: const {
          0: pw.FixedColumnWidth(28),
          1: pw.FlexColumnWidth(2),
          2: pw.FlexColumnWidth(1.3),
          3: pw.FlexColumnWidth(1.7),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: pdfFundoTabela),
            children: [
              for (final t in ['#', 'Data do pagamento', 'Valor', 'Forma de pagamento']) celula(t, cabecalho: true),
            ],
          ),
          for (final (i, p) in pagamentos.indexed)
            pw.TableRow(
              children: [
                celula('${i + 1}'),
                celula('Pago em: ${dataBr(p.dataPagamento)}'),
                celula(formatCurrency(p.valor)),
                celula(p.observacao.isEmpty ? p.formaPagamento : '${p.formaPagamento}\n${p.observacao}'),
              ],
            ),
        ],
      ),
      if (pagamentos.isEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.all(8),
          child: pw.Text(
            'Nenhum pagamento discriminado.',
            style: const pw.TextStyle(fontSize: 9, color: pdfSecundario, fontStyle: pw.FontStyle.italic),
          ),
        ),
    ],
  );
}

pw.Widget _assinatura(pw.ImageProvider? imagem, String nome, bool assinada, String? data) => pw.Column(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    if (imagem != null)
      pw.Container(
        height: 65,
        margin: const pw.EdgeInsets.only(bottom: 5),
        alignment: pw.Alignment.center,
        child: pw.Image(imagem, fit: pw.BoxFit.contain),
      ),
    pw.Container(height: 1, color: _linhaAssinatura),
    pw.SizedBox(height: 7),
    textoPdf(nome, tamanho: 9, negrito: true),
    pw.SizedBox(height: 3),
    textoPdf('Assinatura ${assinada ? 'assinada' : 'pendente'}', tamanho: 8, cor: pdfSecundario),
    if (data != null) textoPdf('Registrada em ${dataBr(data.substring(0, 10))}', tamanho: 8, cor: pdfSecundario),
  ],
);

/// Caixa única da logo nos PDFs (recibo e relatórios): 150x60 pt, sem distorcer, alinhada à direita.
pw.Widget logoPdf(pw.ImageProvider logo) => pw.Container(
  width: 150,
  height: 60,
  alignment: pw.Alignment.topRight,
  child: pw.Image(logo, fit: pw.BoxFit.contain),
);
