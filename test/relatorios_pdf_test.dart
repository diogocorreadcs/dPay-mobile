import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/db/relatorios_repo.dart';
import 'package:dpay_mobile/models/relatorio.dart';
import 'package:dpay_mobile/shared/relatorios_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

bool ehPdf(Uint8List bytes) => ascii.decode(bytes.sublist(0, 5)) == '%PDF-';

void main() {
  late Database db;
  late RelatoriosRepo relatorios;
  late ClientesRepo clientes;
  late RecibosRepo recibos;

  setUp(() async {
    db = await bancoDeTeste();
    addTearDown(db.close);
    relatorios = RelatoriosRepo(db);
    clientes = ClientesRepo(db);
    recibos = RecibosRepo(db);
  });

  test('nomes dos arquivos com o carimbo do desktop', () {
    final agora = DateTime(2027, 1, 2, 3, 4, 5);
    expect(nomeArquivoRelatorioClientes(agora), 'relatorio_clientes_20270102030405.pdf');
    expect(nomeArquivoIrpf(2026, agora), 'demonstrativo_irpf_2026_20270102030405.pdf');
    expect(nomeArquivoRelatorioAlunos(agora), 'relatorio_alunos_20270102030405.pdf');
  });

  test('gera os dois PDFs com acentos, emoji e caracteres fora do Latin-1', () async {
    final id = await clientes.criar(nome: 'Zoë 😀 Nguyễn', cpf: '52998224725');
    await salvarRecibo(
      recibos,
      clienteId: id,
      descricao: 'Viagem — ida e volta ✓',
      notaFiscal: true,
      ano: 2027,
      pagamentos: [pagamento(10000, data: '2027-03-05', forma: 'Cartão de Crédito')],
    );
    await salvarRecibo(recibos, clienteId: id, mes: 4, ano: 2027); // sem pagamentos
    final r = await relatorios.relatorioClientes(const FiltrosRelatorio(anoParcela: 2027));
    expect(ehPdf(await gerarRelatorioClientesPdf(r)), isTrue);
    final porAluno = await relatorios.relatorioClientes(const FiltrosRelatorio(anoParcela: 2027), porAluno: true);
    expect(ehPdf(await gerarRelatorioClientesPdf(porAluno)), isTrue);
    expect(ehPdf(await gerarDemonstrativoIrpfPdf(await relatorios.demonstrativoIrpf(2027))), isTrue);
  });

  test('relatório vazio e ano sem lançamentos', () async {
    final vazio = await relatorios.relatorioClientes(const FiltrosRelatorio(anoParcela: 2030));
    expect(vazio.grupos, isEmpty);
    expect(ehPdf(await gerarRelatorioClientesPdf(vazio)), isTrue);
    expect(ehPdf(await gerarDemonstrativoIrpfPdf(await relatorios.demonstrativoIrpf(2030))), isTrue);
  });

  test('relatório grande quebra em várias páginas sem estourar', () async {
    await db.transaction((tx) async {
      for (var c = 0; c < 30; c++) {
        final cliente = await tx.insert('clientes', {
          'nome': 'Cliente $c',
          'created_at': '2027-01-01T00:00:00Z',
          'updated_at': '2027-01-01T00:00:00Z',
        });
        for (var m = 1; m <= 12; m++) {
          final recibo = await tx.insert('recibos', {
            'cliente_id': cliente,
            'descricao': 'Transporte escolar $m',
            'valor_total': 30000,
            'criado_em': '2027-01-01T12:00:00Z',
            'parcela_mes': m,
            'parcela_ano': 2027,
          });
          for (var p = 1; p <= 3; p++) {
            await tx.insert('recibo_pagamentos', {
              'recibo_id': recibo,
              'data_pagamento': '2027-${m.toString().padLeft(2, '0')}-0$p',
              'valor': 5000,
              'forma_pagamento': 'Pix',
            });
          }
        }
      }
    });
    final r = await relatorios.relatorioClientes(const FiltrosRelatorio(anoParcela: 2027));
    expect(r.grupos.length, 30);
    final clientesPdf = await gerarRelatorioClientesPdf(r);
    final irpfPdf = await gerarDemonstrativoIrpfPdf(await relatorios.demonstrativoIrpf(2027));
    expect(paginas(clientesPdf), greaterThan(10));
    expect(paginas(irpfPdf), greaterThan(1));
  });
  test('logo válida entra; inválida ou corrompida fica de fora sem quebrar os PDFs', () async {
    final logoDpay = File('assets/dpay-icon.png').readAsBytesSync(); // um PNG real qualquer
    final r = await relatorios.relatorioClientes(const FiltrosRelatorio(anoParcela: 2030));
    final d = await relatorios.demonstrativoIrpf(2030);
    for (final gerar in <Future<Uint8List> Function(Uint8List?)>[
      (logo) => gerarRelatorioClientesPdf(r, logo: logo),
      (logo) => gerarDemonstrativoIrpfPdf(d, logo: logo),
    ]) {
      final sem = await gerar(null);
      expect((await gerar(logoDpay)).length, greaterThan(sem.length));
      for (final ruim in [utf8.encode('não sou uma imagem'), Uint8List.sublistView(logoDpay, 0, 40)]) {
        expect(ehPdf(await gerar(Uint8List.fromList(ruim))), isTrue);
      }
    }
  });
}

/// Total de páginas, pelo "/Count" da árvore de páginas.
int paginas(Uint8List pdf) => int.parse(RegExp(r'/Count (\d+)').firstMatch(latin1.decode(pdf))?.group(1) ?? '0');
