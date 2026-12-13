import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/db/empresa_repo.dart';
import 'package:dpay_mobile/screens/clientes_screen.dart';
import 'package:dpay_mobile/screens/recibo_visualizacao_screen.dart';
import 'package:dpay_mobile/shared/money.dart';
import 'package:dpay_mobile/shared/whatsapp.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:dpay_mobile/widgets/links.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  test('linkWhatsApp: só com telefone válido com DDD; mensagem codificada', () {
    expect(linkWhatsApp('(11) 98765-4321').toString(), 'https://wa.me/5511987654321');
    expect(
      linkWhatsApp('11987654321', 'Olá, Ana! R\$ 10,00').toString(),
      'https://wa.me/5511987654321?text=Ol%C3%A1%2C%20Ana!%20R%24%2010%2C00',
    );
    expect(linkWhatsApp(''), isNull);
    expect(linkWhatsApp('98765-4321'), isNull); // sem DDD
  });

  group('ficha do cliente', () {
    late Database db;
    late ClientesRepo clientes;
    late RecibosRepo recibos;
    late List<Uri> abertos;

    Future<void> abrir(WidgetTester tester) async {
      telaAlta(tester);
      await tester.runAsync(() async {
        db = await bancoDeTeste();
        clientes = ClientesRepo(db);
        recibos = RecibosRepo(db);
        final ana = await clientes.criar(nome: 'Ana Souza', telefone: '11987654321');
        final bia = await clientes.criar(nome: 'Bia');
        await salvarRecibo(
          recibos,
          clienteId: ana,
          descricao: 'Recibo da Ana',
          total: 30000,
          pagamentos: [pagamento(10000)],
        );
        await salvarRecibo(recibos, clienteId: bia, descricao: 'Recibo da Bia');
      });
      addTearDown(() => tester.runAsync(db.close));
      abertos = [];
      final original = abrirExterno;
      abrirExterno = (link) async {
        abertos.add(link);
        return true;
      };
      addTearDown(() => abrirExterno = original);
      await tester.pumpWidget(
        MaterialApp(
          theme: dpayTema,
          home: ClientesScreen(clientes: clientes, recibos: recibos),
        ),
      );
      await esperarBanco(tester);
    }

    testWidgets('histórico só do cliente, resumo, Novo recibo e WhatsApp', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Ana Souza'));
      await tester.pump(const Duration(seconds: 1)); // transição; sem pumpAndSettle por causa do indicador
      await esperarBanco(tester);

      expect(find.text('CLIENTE'), findsOneWidget);
      expect(find.text('HISTÓRICO DE RECIBOS'), findsOneWidget);
      expect(find.text('Recibo da Ana'), findsOneWidget);
      expect(find.text('Recibo da Bia'), findsNothing);
      expect(find.text(formatCurrency(20000)), findsOneWidget); // em aberto
      expect(find.text('Novo recibo'), findsOneWidget);

      await tester.tap(find.text('Conversar no WhatsApp'));
      await tester.pump();
      expect(abertos.single.toString(), 'https://wa.me/5511987654321');
    });

    testWidgets('sem telefone: WhatsApp desativado; sem recibos: aviso', (tester) async {
      await abrir(tester);
      await tester.runAsync(() => clientes.criar(nome: 'Caio'));
      await tester.pumpWidget(
        MaterialApp(
          theme: dpayTema,
          home: ClientesScreen(key: UniqueKey(), clientes: clientes, recibos: recibos),
        ),
      );
      await esperarBanco(tester);
      await tester.tap(find.text('Caio'));
      await tester.pump(const Duration(seconds: 1)); // transição; sem pumpAndSettle por causa do indicador
      await esperarBanco(tester);

      final botao = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'WhatsApp: cadastre o telefone com DDD'),
      );
      expect(botao.onPressed, isNull);
      expect(find.text('Nenhum recibo deste cliente ainda.'), findsOneWidget);
    });
  });

  testWidgets('recibo: resumo no WhatsApp do cliente com código, aluno, parcela e valores', (tester) async {
    telaAlta(tester);
    late Database db;
    late RecibosRepo recibos;
    late ClientesRepo clientes;
    late int id;
    await tester.runAsync(() async {
      db = await bancoDeTeste();
      clientes = ClientesRepo(db);
      recibos = RecibosRepo(db);
      await EmpresaRepo(db).salvar(nome: 'Transportes Ana');
      final cliente = await clientes.criar(nome: 'Ana Souza', telefone: '11987654321');
      id = await salvarRecibo(
        recibos,
        clienteId: cliente,
        total: 30000,
        aluno: 'Pedro',
        pagamentos: [pagamento(10000)],
      );
    });
    addTearDown(() => tester.runAsync(db.close));
    final abertos = <Uri>[];
    final original = abrirExterno;
    abrirExterno = (link) async {
      abertos.add(link);
      return true;
    };
    addTearDown(() => abrirExterno = original);

    final recibo = (await tester.runAsync(() => recibos.buscar(id)))!;
    final mensagem = mensagemReciboWhatsApp(recibo, 'Transportes Ana');
    expect(
      mensagem,
      'Olá, Ana! Segue o resumo do RECIBO 00001:\n'
      'Aluno: Pedro · Parcela: Março de 2026\n'
      'Total: ${formatCurrency(30000)} · Pago: ${formatCurrency(10000)} · Falta: ${formatCurrency(20000)}\n'
      'Transportes Ana',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: dpayTema,
        home: ReciboVisualizacaoScreen(recibos: recibos, clientes: clientes, reciboId: id),
      ),
    );
    await esperarBanco(tester);
    await tester.tap(find.text('Enviar resumo no WhatsApp'));
    await tester.pump();
    expect(abertos.single.host, 'wa.me');
    expect(abertos.single.path, '/5511987654321');
    expect(abertos.single.queryParameters['text'], mensagem);
  });
}
