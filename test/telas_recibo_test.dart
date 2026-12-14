import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/screens/recibo_editor_screen.dart';
import 'package:dpay_mobile/screens/recibos_screen.dart';
import 'package:dpay_mobile/shared/money.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  late Database db;
  late RecibosRepo recibos;
  late ClientesRepo clientes;
  late int clienteId;

  Future<void> preparar(WidgetTester tester) async {
    telaAlta(tester);
    await tester.runAsync(() async {
      db = await bancoDeTeste();
      recibos = RecibosRepo(db);
      clientes = ClientesRepo(db);
      clienteId = await clientes.criar(nome: 'Ana', telefone: '11987654321');
    });
    // Fecha mesmo se o teste falhar: o banco em memória é reaproveitado por quem abrir o mesmo caminho.
    addTearDown(() => tester.runAsync(db.close));
  }

  Future<void> abrir(WidgetTester tester, Widget tela) async {
    await tester.pumpWidget(MaterialApp(theme: dpayTema, home: tela));
    await esperarBanco(tester);
  }

  Finder campo(String rotulo) => find.widgetWithText(TextField, rotulo);

  testWidgets('lista: busca por aluno, filtros de cliente e aluno, Com saldo e aviso de backup', (tester) async {
    await preparar(tester);
    await tester.runAsync(() async {
      final bia = await clientes.criar(nome: 'Bia');
      await salvarRecibo(recibos, clienteId: clienteId, descricao: 'Pedro da Ana', aluno: 'Pedro');
      await salvarRecibo(
        recibos,
        clienteId: clienteId,
        descricao: 'Lia da Ana',
        aluno: 'Lía',
        pagamentos: [pagamento(30000)],
      );
      await salvarRecibo(recibos, clienteId: bia, descricao: 'Pedro da Bia', aluno: 'Pedro');
    });
    var irParaBackup = 0;
    await abrir(tester, RecibosScreen(recibos: recibos, clientes: clientes, aoIrParaBackup: () => irParaBackup++));

    // Nunca houve backup: o aviso leva à aba Configurações.
    await tester.tap(find.text('Nenhum backup exportado ainda. Toque para fazer o primeiro.'));
    expect(irParaBackup, 1);

    await tester.enterText(campo('Buscar recibos'), 'lia'); // sem acento acha "Lía"
    await tester.pump();
    expect(find.text('Lia da Ana'), findsOneWidget);
    expect(find.text('Pedro da Ana'), findsNothing);
    await tester.enterText(campo('Buscar recibos'), '');
    await tester.pump();

    // Aluno com o mesmo nome em clientes diferentes são alunos diferentes.
    await tester.tap(find.text('Todos os alunos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedro · Bia').last);
    await tester.pumpAndSettle();
    expect(find.text('Pedro da Bia'), findsOneWidget);
    expect(find.text('Pedro da Ana'), findsNothing);

    // Trocar para um cliente sem esse aluno limpa o aluno.
    await tester.tap(find.text('Todos os clientes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ana').last);
    await tester.pumpAndSettle();
    expect(find.text('Todos os alunos'), findsOneWidget);
    expect(find.text('Pedro da Ana'), findsOneWidget);
    expect(find.text('Lia da Ana'), findsOneWidget);
    expect(find.text('Pedro da Bia'), findsNothing);

    await tester.tap(find.text('Com saldo')); // aplica "Em aberto"
    await tester.pump();
    expect(find.text('Lia da Ana'), findsNothing);
    expect(find.text('Pedro da Ana'), findsOneWidget);
  });

  testWidgets('lista: filtros de situação, NF, busca e código do recibo', (tester) async {
    await preparar(tester);
    await tester.runAsync(() async {
      await salvarRecibo(recibos, clienteId: clienteId, descricao: 'Recibo pendente', total: 100, notaFiscal: true);
      await salvarRecibo(
        recibos,
        clienteId: clienteId,
        descricao: 'Recibo quitado',
        total: 100,
        pagamentos: [pagamento(100)],
      );
    });
    await abrir(tester, RecibosScreen(recibos: recibos, clientes: clientes));

    // Padrão "Todos", como no desktop.
    expect(find.text('Recibo pendente'), findsOneWidget);
    expect(find.text('Recibo quitado'), findsOneWidget);
    expect(find.text('RECIBO 00001'), findsOneWidget);
    expect(find.textContaining('Parcela: Março de 2026'), findsNWidgets(2));

    await tester.tap(find.descendant(of: find.byType(SegmentedButton<String>), matching: find.text('Em aberto')));
    await tester.pump();
    expect(find.text('Recibo quitado'), findsNothing);

    await tester.tap(find.text('Quitados'));
    await tester.pump();
    expect(find.text('Recibo pendente'), findsNothing);
    expect(find.text('Recibo quitado'), findsOneWidget);

    await tester.tap(find.text('Todos'));
    await tester.pump();
    await tester.enterText(campo('Buscar recibos'), 'PENDENTE');
    await tester.pump();
    expect(find.text('Recibo quitado'), findsNothing);
    expect(find.text('Recibo pendente'), findsOneWidget);

    await tester.enterText(campo('Buscar recibos'), 'nada disso');
    await tester.pump();
    expect(find.text('Nenhum recibo corresponde aos filtros'), findsOneWidget);
  });

  testWidgets('Visualizar abre o documento somente leitura', (tester) async {
    await preparar(tester);
    await tester.runAsync(
      () =>
          salvarRecibo(recibos, clienteId: clienteId, descricao: 'Março', total: 30000, pagamentos: [pagamento(10000)]),
    );
    await abrir(tester, RecibosScreen(recibos: recibos, clientes: clientes));

    await tester.tap(find.text('Visualizar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // transição da rota
    await esperarBanco(tester);
    expect(find.text('Recibo 00001'), findsOneWidget);
    expect(find.text('RECIBO PARA'), findsOneWidget);
    expect(find.text('(11) 98765-4321'), findsOneWidget);
    expect(find.text('Saldo pendente'), findsOneWidget);
    expect(find.text('R\$ 200,00'), findsOneWidget); // Falta
    expect(find.text('05/03/2026 · Pix'), findsOneWidget);
    expect(find.text('Sem nota fiscal'), findsOneWidget);
  });

  testWidgets('editor: assistente de parcela, extrato e salvar', (tester) async {
    await preparar(tester);
    await abrir(tester, ReciboEditorScreen(recibos: recibos, clientes: clientes, clienteId: clienteId));

    await tester.enterText(campo('Nome do(a) aluno(a)'), 'Pedro');
    await tester.enterText(campo('Ano'), '2026');
    await tester.pump();
    final descricao = tester.widget<TextField>(campo('Descrição do serviço *')).controller!.text;
    expect(descricao, startsWith('Transporte escolar do aluno Pedro, referente ao mês '));

    await tester.tap(find.text('da aluna'));
    await tester.pump();
    expect(
      tester.widget<TextField>(campo('Descrição do serviço *')).controller!.text,
      startsWith('Transporte escolar da aluna Pedro'),
    );

    await tester.enterText(campo('Valor total (R\$) *'), '300');
    await tester.tap(find.text('Adicionar pagamento'));
    await tester.pump();
    expect(tester.widget<TextField>(campo('Valor (R\$)')).controller!.text, '300,00'); // já vem com o que falta
    await tester.tap(find.text('Nota fiscal emitida para este recibo'));
    await tester.pump();

    await tester.tap(find.text('Salvar recibo'));
    await esperarBanco(tester);

    final salvo = (await tester.runAsync(recibos.listar))!.single;
    expect((salvo.valorTotal, salvo.valorPago, salvo.quitado, salvo.notaFiscal), (30000, 30000, true, true));
    expect((salvo.parcelaArtigo, salvo.parcelaNomeAluno, salvo.parcelaAno), ('da', 'Pedro', 2026));
  });

  testWidgets('editor: extrato acima do total mostra o erro e não salva', (tester) async {
    await preparar(tester);
    await abrir(tester, ReciboEditorScreen(recibos: recibos, clientes: clientes, clienteId: clienteId));

    await tester.enterText(campo('Descrição do serviço *'), 'Mensalidade');
    await tester.enterText(campo('Valor total (R\$) *'), '100');
    await tester.tap(find.text('Adicionar pagamento'));
    await tester.pump();
    await tester.enterText(campo('Valor (R\$)'), '150');
    await tester.tap(find.text('Salvar recibo'));
    await esperarBanco(tester);

    expect(find.textContaining('passa do valor total'), findsOneWidget);
    expect(await tester.runAsync(recibos.listar), isEmpty);
  });

  testWidgets('Repetir próximo mês: parcela seguinte, mesmo valor, sem NF e sem extrato', (tester) async {
    await preparar(tester);
    final origem = (await tester.runAsync(
      () => salvarRecibo(
        recibos,
        clienteId: clienteId,
        descricao: 'Transporte escolar do aluno Pedro, referente ao mês Dezembro/2026.',
        mes: 12,
        ano: 2026,
        notaFiscal: true,
        pagamentos: [pagamento(30000)],
      ),
    ))!;
    await abrir(tester, ReciboEditorScreen(recibos: recibos, clientes: clientes, repetirDe: origem));

    expect(
      tester.widget<TextField>(campo('Descrição do serviço *')).controller!.text,
      'Transporte escolar do aluno Pedro, referente ao mês Janeiro/2027.',
    );
    expect(tester.widget<TextField>(campo('Ano')).controller!.text, '2027');
    expect(find.text('Adicione cada pagamento para detalhar data, valor e forma.'), findsOneWidget);

    await tester.tap(find.text('Salvar recibo'));
    await esperarBanco(tester);
    final novo = (await tester.runAsync(recibos.listar))!.first;
    expect(novo.id, isNot(origem));
    expect(
      (novo.valorTotal, novo.valorPago, novo.notaFiscal, novo.parcelaMes, novo.parcelaAno),
      (30000, 0, false, 1, 2027),
    );
  });

  testWidgets('lista: Receber parcial recalcula Pago e Falta; Quitar fecha o recibo; filtro Parciais', (tester) async {
    await preparar(tester);
    await tester.runAsync(() => salvarRecibo(recibos, clienteId: clienteId, descricao: 'Mensalidade', total: 35000));
    await abrir(tester, RecibosScreen(recibos: recibos, clientes: clientes));

    await tester.tap(find.text('Receber'));
    await tester.pumpAndSettle();
    expect(find.text('Quitar ${formatCurrency(35000)}'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Valor (R\$)'), '100,00');
    await tester.pump();
    expect(find.text(formatCurrency(25000)), findsOneWidget); // Falta já recalculada antes de gravar
    await tester.tap(find.text('Registrar pagamento parcial'));
    await esperarBanco(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Falta ${formatCurrency(25000)}'), findsWidgets);

    await tester.tap(find.text('Parciais'));
    await tester.pump();
    expect(find.text('Mensalidade'), findsOneWidget);

    await tester.tap(find.text('Receber'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar ${formatCurrency(25000)}'));
    await esperarBanco(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitados'));
    await tester.pump();
    expect(find.text('Quitado'), findsOneWidget);
    expect(find.text('Receber'), findsNothing);
  });
}
