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
const _texto = PdfColor.fromInt(0xFF13221B);
const _secundario = PdfColor.fromInt(0xFF4B6156);
const _pago = PdfColor.fromInt(0xFF146B43);
const _pendente = PdfColor.fromInt(0xFF8A5600);
const _pendenteFundo = PdfColor.fromInt(0xFFFEF3C7);
const _borda = PdfColor.fromInt(0xFFDCE5DF);
const _linhaTabela = PdfColor.fromInt(0xFFE8EEE9);
const _fundoTabela = PdfColor.fromInt(0xFFF6F9F7);
const _linhaAssinatura = PdfColor.fromInt(0xFF83948A);

/// A Helvetica padrão do PDF (sem fonte embutida no APK) só tem o Latin-1, que cobre os acentos do
/// português. O que passar disso (emoji, "—", letras de outros alfabetos) vira "?".
String latin1Seguro(String texto) => String.fromCharCodes(texto.runes.map((r) => r <= 0xFF ? r : 0x3F));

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
  final carimbo = [
    agora.year,
    agora.month,
    agora.day,
    agora.hour,
    agora.minute,
    agora.second,
  ].map((n) => n.toString().padLeft(2, '0')).join();
  return 'recibo_${nome}_$carimbo.pdf';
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
}) async {
  Future<Uint8List> montar(bool comImagens) {
    pw.ImageProvider? imagem(Uint8List? bytes) {
      if (!comImagens || bytes == null || bytes.isEmpty) return null;
      try {
        return pw.MemoryImage(bytes); // lê o cabeçalho e recusa formato desconhecido
      } catch (_) {
        return null;
      }
    }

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
  }

  try {
    return await montar(true);
  } catch (_) {
    // Imagem com cabeçalho válido, mas corrompida: só falha ao montar. Sai sem as imagens.
    return montar(false);
  }
}

pw.Widget _t(String texto, {double tamanho = 11, PdfColor cor = _texto, bool negrito = false, pw.TextAlign? alinhar}) =>
    pw.Text(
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
    child: _t(texto, tamanho: 9, cor: _secundario, alinhar: alinhar),
  );

  return [
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _t('RECIBO PARA', tamanho: 8, cor: _secundario, negrito: true),
              pw.SizedBox(height: 8),
              _t(r.clienteNome, tamanho: 19, negrito: true),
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
              if (logo != null)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 9),
                  child: pw.ConstrainedBox(
                    constraints: const pw.BoxConstraints(maxWidth: 135, maxHeight: 58),
                    child: pw.Image(logo, fit: pw.BoxFit.contain),
                  ),
                ),
              _t(empresa.nomeExibicao, tamanho: 12, negrito: true, alinhar: pw.TextAlign.right),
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
    _t(
      'Situação financeira: ${r.quitado ? 'Quitado' : 'Saldo pendente'}',
      tamanho: 9,
      negrito: true,
      cor: r.quitado ? _pago : _pendente,
    ),
    apoio('Nota fiscal: ${r.notaFiscal ? 'Emitida' : 'Não emitida'}'),
    if (r.parcela != null) apoio('Parcela: ${r.parcela}'),
    pw.Align(
      alignment: pw.Alignment.centerRight,
      child: apoio('Criado em ${dataPorExtenso(DateTime.parse(r.criadoEm).toLocal())}'),
    ),
    pw.SizedBox(height: 19),
    _t('Extrato de pagamentos', negrito: true),
    pw.SizedBox(height: 9),
    _extrato(pagamentos),
    pw.SizedBox(height: 19),
    _t('Descrição', negrito: true),
    pw.SizedBox(height: 9),
    _t(r.descricao),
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
    color: pendente ? _pendenteFundo : null,
    border: pw.Border.all(color: _borda),
    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      _t(rotulo, tamanho: 8, cor: _secundario),
      pw.SizedBox(height: 6),
      _t(formatCurrency(centavos), tamanho: 13, negrito: true, cor: pendente ? _pendente : _texto),
    ],
  ),
);

pw.Widget _extrato(List<Pagamento> pagamentos) {
  pw.Widget celula(String texto, {bool cabecalho = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    child: _t(texto, tamanho: cabecalho ? 8 : 9, cor: cabecalho ? _secundario : _texto, negrito: cabecalho),
  );
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Table(
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _linhaTabela)),
        columnWidths: const {
          0: pw.FixedColumnWidth(28),
          1: pw.FlexColumnWidth(2),
          2: pw.FlexColumnWidth(1.3),
          3: pw.FlexColumnWidth(1.7),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _fundoTabela),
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
                celula(p.formaPagamento),
              ],
            ),
        ],
      ),
      if (pagamentos.isEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.all(8),
          child: pw.Text(
            'Nenhum pagamento discriminado.',
            style: pw.TextStyle(fontSize: 9, color: _secundario, fontStyle: pw.FontStyle.italic),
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
    _t(nome, tamanho: 9, negrito: true),
    pw.SizedBox(height: 3),
    _t('Assinatura ${assinada ? 'assinada' : 'pendente'}', tamanho: 8, cor: _secundario),
    if (data != null) _t('Registrada em ${dataBr(data.substring(0, 10))}', tamanho: 8, cor: _secundario),
  ],
);
