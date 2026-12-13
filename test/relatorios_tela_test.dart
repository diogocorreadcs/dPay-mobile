import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/db/relatorios_repo.dart';
import 'package:dpay_mobile/screens/relatorios_screen.dart';
import 'package:dpay_mobile/shared/money.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  late Database db;
  late ClientesRepo clientes;
  late RecibosRepo recibos;
  final ano = DateTime.now().year; // as duas seções abrem no ano atual

  Future<void> abrir(WidgetTester tester, {bool comDados = true}) async {
    telaAlta(tester);
    await tester.runAsync(() async {
      db = await bancoDeTeste();
      clientes = ClientesRepo(db);
      recibos = RecibosRepo(db);
      if (comDados) {
        final ana = await clientes.criar(nome: 'Ana');
        await salvarRecibo(
          recibos,
          clienteId: ana,
          descricao: 'Transporte de março',
          total: 30000,
          notaFiscal: true,
          ano: ano,
          pagamentos: [pagamento(10000, data: '$ano-03-05')],
        );
      }
    });
    addTearDown(() => tester.runAsync(db.close));
    await tester.pumpWidget(
      MaterialApp(
        theme: dpayTema,
        home: RelatoriosScreen(relatorios: RelatoriosRepo(db), clientes: clientes),
      ),
    );
    await esperarBanco(tester);
  }

  testWidgets('por cliente: totais, calendário, recibo e filtros', (tester) async {
    await abrir(tester);
    expect(find.text('Relatório por cliente'), findsOneWidget);
    expect(find.text('Total contratado'), findsOneWidget);
    expect(find.text(formatCurrency(30000)), findsOneWidget);
    expect(find.text('Em aberto'), findsOneWidget);
    expect(find.text('Transporte de março'), findsOneWidget);
    expect(find.text('Saldo pendente'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Março: Pendente'), findsOneWidget);

    // Situação "Quitados" esconde o recibo e mostra o estado vazio do desktop.
    await tester.tap(find.text('Filtros'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todas').at(1)); // a primeira é a forma de pagamento
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitados').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar'));
    await tester.pump(const Duration(seconds: 1)); // fecha a folha; sem pumpAndSettle por causa do indicador
    await esperarBanco(tester);
    expect(find.text('Filtros (1)'), findsOneWidget);
    expect(find.text('Nenhum recibo corresponde aos filtros'), findsOneWidget);
    expect(find.textContaining('Situação: Quitados'), findsOneWidget);
  });

  testWidgets('IRPF: resumo, meses, cliente e copiar resumo', (tester) async {
    String? copiado;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copiado = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await abrir(tester);
    await tester.tap(find.text('IRPF'));
    await tester.pump();
    await esperarBanco(tester);
    expect(find.text('Declaração de Imposto de Renda'), findsOneWidget);
    expect(find.text('Total recebido no ano'), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.text('Março'), findsOneWidget);
    expect(find.text('CPF não informado'), findsOneWidget);

    await tester.tap(find.text('Copiar resumo'));
    await tester.pump();
    expect(copiado, contains('Ano-calendário: $ano'));
    expect(find.text('Resumo copiado para a área de transferência.'), findsOneWidget);
  });

  testWidgets('sem dados: estados vazios das duas seções', (tester) async {
    await abrir(tester, comDados: false);
    expect(find.text('Nenhum recibo corresponde aos filtros'), findsOneWidget);

    await tester.tap(find.text('IRPF'));
    await tester.pump();
    await esperarBanco(tester);
    expect(find.text('Nenhum lançamento neste ano-calendário.'), findsOneWidget);
    expect(find.text('0 / 0'), findsOneWidget);
  });
}
