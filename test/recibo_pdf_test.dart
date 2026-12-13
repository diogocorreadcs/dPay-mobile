import 'dart:convert';
import 'dart:typed_data';

import 'package:dpay_mobile/models/empresa.dart';
import 'package:dpay_mobile/models/pagamento.dart';
import 'package:dpay_mobile/models/recibo.dart';
import 'package:dpay_mobile/shared/recibo_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

// PNG 1x1 válido.
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

Recibo recibo({
  String cliente = 'João da Conceição',
  String descricao = 'Transporte escolar do aluno Pedro, referente ao mês Março/2026.',
  int pago = 10000,
  bool empresaAssinou = true,
  bool clienteAssinou = true,
}) => Recibo(
  id: 7,
  clienteId: 1,
  clienteNome: cliente,
  clienteCpf: '52998224725',
  clienteTelefone: '11987654321',
  clienteEndereco: 'Rua das Acácias, 12 — Bloco B',
  descricao: descricao,
  valorTotal: 30000,
  valorPago: pago,
  criadoEm: '2026-03-01T12:00:00Z',
  notaFiscal: true,
  parcelaArtigo: 'do',
  parcelaNomeAluno: 'Pedro',
  parcelaMes: 3,
  parcelaAno: 2026,
  empresaAssinou: empresaAssinou,
  empresaAssinadaEm: empresaAssinou ? '2026-03-02 10:00:00' : null,
  clienteAssinou: clienteAssinou,
  clienteAssinadoEm: clienteAssinou ? '2026-03-02 10:05:00' : null,
  assinaturaCliente: null,
);

const empresa = Empresa(
  nomeFantasia: 'Transportes Ação',
  razaoSocial: 'Ação Transportes LTDA',
  cnpj: '11222333000181',
  telefone: '1133334444',
  logo: null,
  assinatura: null,
);

const pagamentos = [
  Pagamento(id: 1, reciboId: 7, dataPagamento: '2026-03-05', valor: 5000, formaPagamento: 'Pix'),
  Pagamento(id: 2, reciboId: 7, dataPagamento: '2026-03-10', valor: 5000, formaPagamento: 'Cartão de Crédito'),
];

bool ehPdf(Uint8List bytes) => ascii.decode(bytes.sublist(0, 5)) == '%PDF-';

void main() {
  test('latin1Seguro mantém os acentos do português e troca o resto por "?"', () {
    expect(
      latin1Seguro('João Conceição, ação, pão, avô, Ñandú · R\$ 1,00'),
      'João Conceição, ação, pão, avô, Ñandú · R\$ 1,00',
    );
    expect(latin1Seguro('Ana 😀'), 'Ana ?');
    expect(latin1Seguro('A — B'), 'A ? B');
    expect(latin1Seguro('Đorđe'), '?or?e');
  });

  test('nomeArquivoPdf segue o createFileName do desktop', () {
    final agora = DateTime(2026, 12, 6, 9, 5, 7);
    expect(nomeArquivoPdf('João da Conceição', agora), 'recibo_Joao_da_Conceicao_20261206090507.pdf');
    expect(nomeArquivoPdf('ÇÃO Ávila', agora), 'recibo_CAO_Avila_20261206090507.pdf');
    expect(nomeArquivoPdf(' Ana/../x 😀 ', agora), 'recibo_Ana_x_20261206090507.pdf');
    expect(nomeArquivoPdf('😀', agora), 'recibo_cliente_20261206090507.pdf');
    expect(nomeArquivoPdf('a' * 80, agora), 'recibo_${'a' * 60}_20261206090507.pdf');
  });

  test('gera o PDF com acentos, emoji e caracteres fora do Latin-1 sem falhar', () async {
    final bytes = await gerarReciboPdf(
      recibo: recibo(cliente: 'Zoë 😀 Nguyễn', descricao: 'Viagem — ida e volta ✓'),
      pagamentos: pagamentos,
      empresa: empresa,
    );
    expect(ehPdf(bytes), isTrue);
  });

  test('recibo sem pagamentos, sem assinaturas e sem imagens', () async {
    final bytes = await gerarReciboPdf(
      recibo: recibo(pago: 0, empresaAssinou: false, clienteAssinou: false),
      pagamentos: const [],
      empresa: const Empresa(nomeFantasia: '', razaoSocial: '', cnpj: '', telefone: '', logo: null, assinatura: null),
    );
    expect(ehPdf(bytes), isTrue);
  });

  test('imagens válidas entram; imagem inválida ou corrompida fica de fora sem quebrar o PDF', () async {
    Future<Uint8List> gerar(Uint8List? imagem) => gerarReciboPdf(
      recibo: recibo(),
      pagamentos: pagamentos,
      empresa: empresa,
      logo: imagem,
      assinaturaEmpresa: imagem,
      assinaturaCliente: imagem,
    );
    final semImagem = await gerar(null);
    final comImagem = await gerar(png);
    expect(comImagem.length, greaterThan(semImagem.length));

    final lixo = await gerar(Uint8List.fromList(utf8.encode('não sou uma imagem')));
    final cortada = await gerar(Uint8List.sublistView(png, 0, 30)); // cabeçalho PNG, dados faltando
    for (final pdf in [lixo, cortada]) {
      expect(ehPdf(pdf), isTrue);
    }
  });
}
