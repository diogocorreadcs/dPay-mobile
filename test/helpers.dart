import 'dart:ui' show Size;

import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Banco em memória com o schema atual (sqflite_ffi no Windows).
Future<Database> bancoDeTeste() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  return abrirBanco(inMemoryDatabasePath);
}

PagamentoInput pagamento(int valor, {String data = '2026-03-05', String forma = 'Pix'}) =>
    (data: data, valor: valor, forma: forma, observacao: '');

/// salvar() com valores padrão válidos, para os testes só informarem o que importa.
Future<int> salvarRecibo(
  RecibosRepo recibos, {
  int? id,
  required int clienteId,
  String descricao = 'Transporte escolar',
  int total = 30000,
  bool notaFiscal = false,
  String artigo = 'do',
  String aluno = 'Pedro',
  int mes = 3,
  int ano = 2026,
  List<PagamentoInput> pagamentos = const [],
  bool recorrente = false,
}) => recibos.salvar(
  id: id,
  clienteId: clienteId,
  descricao: descricao,
  valorTotal: total,
  notaFiscal: notaFiscal,
  parcelaArtigo: artigo,
  parcelaNomeAluno: aluno,
  parcelaMes: mes,
  parcelaAno: ano,
  pagamentos: pagamentos,
  recorrente: recorrente,
);

/// As consultas do sqflite_ffi rodam fora do relógio falso do testWidgets: alterna runAsync e pump.
Future<void> esperarBanco(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

/// Tela alta, para o ListView montar a página inteira sem precisar rolar.
void telaAlta(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
