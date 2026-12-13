import 'dart:io';
import 'dart:typed_data';

import 'package:dpay_mobile/db/backup.dart';
import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/empresa_repo.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/screens/recibo_editor_screen.dart';
import 'package:dpay_mobile/screens/recibo_visualizacao_screen.dart';
import 'package:dpay_mobile/screens/recibos_screen.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

Matcher erro(String mensagem) => throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', mensagem));

void main() {
  late Directory pasta;
  late Database db;
  late RecibosRepo recibos;
  late ClientesRepo clientes;
  late EmpresaRepo midia;
  late int clienteId;
  late int reciboId;

  setUp(() async {
    await bancoDeTeste().then((b) => b.close()); // configura o sqflite_ffi
    pasta = await Directory.systemTemp.createTemp('dpay_assinaturas_');
    db = await abrirBanco(p.join(pasta.path, 'dpay.db'));
    recibos = RecibosRepo(db);
    clientes = ClientesRepo(db);
    midia = EmpresaRepo(db);
    clienteId = await clientes.criar(nome: 'Ana');
    reciboId = await salvarRecibo(recibos, clienteId: clienteId);
    addTearDown(() async {
      if (db.isOpen) await db.close();
      await pasta.delete(recursive: true);
    });
  });

  Future<String> desenhoDoCliente() => midia.guardarImagem(prefixoAssinaturaCliente(reciboId), 'png', png);

  test('migração v3 -> v4: recibos existentes ficam pendentes e os CHECKs valem', () async {
    final caminho = p.join(pasta.path, 'v3.db');
    final v3 = await abrirBanco(caminho, 3);
    final id = await salvarReciboV3(v3);
    await v3.close();

    final v4 = await abrirBanco(caminho, 4);
    addTearDown(v4.close);
    final r = (await RecibosRepo(v4).buscar(id))!;
    expect(
      (r.empresaAssinou, r.clienteAssinou, r.empresaAssinadaEm, r.clienteAssinadoEm, r.assinaturaCliente),
      (false, false, null, null, null),
    );
    expect(r.bloqueado, isFalse);
    await expectLater(
      v4.update('recibos', {'status_assinatura': 'TALVEZ'}, where: 'id = ?', whereArgs: [id]),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      v4.update('recibos', {'empresa_assinou': 2}, where: 'id = ?', whereArgs: [id]),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('assinatura da empresa: marca com a data da primeira vez e desmarca limpando a data', () async {
    await recibos.registrarAssinatura(reciboId, ParteAssinatura.empresa, true);
    var r = (await recibos.buscar(reciboId))!;
    expect(r.empresaAssinou, isTrue);
    expect(r.empresaAssinadaEm, matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')));

    await db.update('recibos', {'empresa_assinada_em': '2020-01-02 10:00:00'});
    await recibos.registrarAssinatura(reciboId, ParteAssinatura.empresa, true);
    expect((await recibos.buscar(reciboId))!.empresaAssinadaEm, '2020-01-02 10:00:00');

    await recibos.registrarAssinatura(reciboId, ParteAssinatura.empresa, false);
    r = (await recibos.buscar(reciboId))!;
    expect((r.empresaAssinou, r.empresaAssinadaEm, r.bloqueado), (false, null, false));
    await expectLater(
      recibos.registrarAssinatura(999, ParteAssinatura.empresa, true),
      erro('Este recibo não foi encontrado.'),
    );
  });

  test('recibo assinado não pode ser alterado, mas pode ser repetido', () async {
    for (final parte in ParteAssinatura.values) {
      await recibos.registrarAssinatura(reciboId, parte, true);
      expect((await recibos.buscar(reciboId))!.bloqueado, isTrue);
      await expectLater(
        salvarRecibo(recibos, id: reciboId, clienteId: clienteId, descricao: 'Outra'),
        erro('Desmarque as assinaturas antes de alterar este recibo.'),
      );
      await recibos.registrarAssinatura(reciboId, parte, false);
    }
    expect(await salvarRecibo(recibos, clienteId: clienteId, mes: 4), isNot(reciboId)); // repetir cria outro
    await salvarRecibo(recibos, id: reciboId, clienteId: clienteId, descricao: 'Liberado');
    expect((await recibos.buscar(reciboId))!.descricao, 'Liberado');
  });

  test('assinatura do cliente: guarda o desenho, troca apagando o anterior e desmarcar apaga o arquivo', () async {
    final primeiro = await desenhoDoCliente();
    await recibos.registrarAssinatura(reciboId, ParteAssinatura.cliente, true, imagemCliente: primeiro);
    var r = (await recibos.buscar(reciboId))!;
    expect((r.clienteAssinou, r.assinaturaCliente), (true, primeiro));
    expect(r.clienteAssinadoEm, isNotNull);

    final segundo = await desenhoDoCliente();
    await recibos.registrarAssinatura(reciboId, ParteAssinatura.cliente, true, imagemCliente: segundo);
    expect(midia.imagem(primeiro), isNull);
    expect(midia.imagem(segundo), isNotNull);

    // A limpeza das imagens da empresa não toca no desenho do cliente.
    await midia.salvar(nome: 'Transportes Ana');
    expect(midia.imagem(segundo), isNotNull);

    await recibos.registrarAssinatura(reciboId, ParteAssinatura.cliente, false);
    r = (await recibos.buscar(reciboId))!;
    expect((r.clienteAssinou, r.clienteAssinadoEm, r.assinaturaCliente), (false, null, null));
    expect(midia.imagem(segundo), isNull);

    await recibos.registrarAssinatura(reciboId, ParteAssinatura.cliente, true); // sem desenho
    expect((await recibos.buscar(reciboId))!.clienteAssinou, isTrue);
    await expectLater(
      recibos.registrarAssinatura(reciboId, ParteAssinatura.empresa, true, imagemCliente: await desenhoDoCliente()),
      erro('O estado da assinatura é inválido.'),
    );
  });

  test('backup e restauração levam a assinatura desenhada pelo cliente', () async {
    final desenho = await desenhoDoCliente();
    await recibos.registrarAssinatura(reciboId, ParteAssinatura.cliente, true, imagemCliente: desenho);
    final backup = File(p.join(pasta.path, 'backup.zip'))..writeAsBytesSync(await gerarBackup(db));

    await Directory(p.join(pasta.path, 'outro')).create();
    final outro = await abrirBanco(p.join(pasta.path, 'outro', 'dpay.db'));
    final novo = await restaurarBackup(outro, backup.path);
    addTearDown(novo.close);

    final r = (await RecibosRepo(novo).buscar(reciboId))!;
    expect((r.clienteAssinou, r.assinaturaCliente), (true, desenho));
    expect(EmpresaRepo(novo).imagem(desenho)!.readAsBytesSync(), png);
  });

  group('telas', () {
    Future<void> abrir(WidgetTester tester, Widget tela) async {
      telaAlta(tester);
      await tester.pumpWidget(MaterialApp(theme: dpayTema, home: tela));
      await esperarBanco(tester);
    }

    testWidgets('visualização: marcar a empresa bloqueia; o cliente desenha na folha e salva', (tester) async {
      await abrir(tester, ReciboVisualizacaoScreen(recibos: recibos, clientes: clientes, reciboId: reciboId));
      expect(find.text('Editar recibo'), findsOneWidget);

      await tester.tap(find.text('Empresa assinou'));
      await esperarBanco(tester);
      expect(find.text('Assinatura da empresa registrada.'), findsOneWidget);
      expect(find.text('Bloqueado por assinatura'), findsOneWidget);
      expect(find.textContaining('Edição bloqueada'), findsOneWidget);

      await tester.tap(find.text('Cliente assinou'));
      await tester.pumpAndSettle();
      final salvar = find.widgetWithText(FilledButton, 'Salvar assinatura');
      expect(tester.widget<FilledButton>(salvar).onPressed, isNull); // nada desenhado ainda
      final area = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Área para o cliente assinar');
      await tester.drag(area, const Offset(120, 20));
      await tester.pump();
      await tester.tap(salvar);
      for (var i = 0; i < 4; i++) {
        await esperarBanco(tester); // o PNG (toImage) e o banco completam fora do relógio falso
      }
      await tester.pumpAndSettle();

      final r = (await tester.runAsync(() => recibos.buscar(reciboId)))!;
      expect(r.clienteAssinou, isTrue);
      expect(r.assinaturaCliente, startsWith('${prefixoAssinaturaCliente(reciboId)}-'));
      expect(midia.imagem(r.assinaturaCliente), isNotNull);
      expect(find.text('Assinatura do cliente registrada.'), findsOneWidget);
    });

    testWidgets('visualização: "Registrar sem desenho" marca o cliente sem imagem', (tester) async {
      await abrir(tester, ReciboVisualizacaoScreen(recibos: recibos, clientes: clientes, reciboId: reciboId));
      await tester.tap(find.text('Cliente assinou'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar sem desenho'));
      await esperarBanco(tester);
      await tester.pumpAndSettle();

      final r = (await tester.runAsync(() => recibos.buscar(reciboId)))!;
      expect((r.clienteAssinou, r.assinaturaCliente), (true, null));
    });

    testWidgets('lista: indicador "Bloqueados por assinatura" e Editar desativado', (tester) async {
      await tester.runAsync(() => recibos.registrarAssinatura(reciboId, ParteAssinatura.cliente, true));
      await abrir(tester, RecibosScreen(recibos: recibos, clientes: clientes));

      expect(find.text('Bloqueados por assinatura'), findsOneWidget);
      expect(find.textContaining('Empresa: pendente', findRichText: true), findsOneWidget);
      expect(find.textContaining('Cliente: assinou', findRichText: true), findsOneWidget);
      expect(find.textContaining('Bloqueado por assinatura.'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Editar')).onPressed, isNull);
    });

    testWidgets('editor aberto num recibo assinado mostra o aviso e não salva', (tester) async {
      await tester.runAsync(() => recibos.registrarAssinatura(reciboId, ParteAssinatura.empresa, true));
      await abrir(tester, ReciboEditorScreen(recibos: recibos, clientes: clientes, reciboId: reciboId));
      expect(find.textContaining('possui assinatura registrada'), findsOneWidget);
      expect(find.text('Salvar recibo'), findsNothing);
    });
  });
}

/// Recibo inserido direto no schema v3 (antes das colunas de assinatura).
Future<int> salvarReciboV3(Database v3) async {
  final cliente = await v3.insert('clientes', {'nome': 'Bia', 'created_at': 'x', 'updated_at': 'x'});
  return v3.insert('recibos', {
    'cliente_id': cliente,
    'descricao': 'Antigo',
    'valor_total': 5000,
    'criado_em': '2026-01-01T00:00:00Z',
    'parcela_artigo': 'do',
    'parcela_mes': 1,
    'parcela_ano': 2026,
  });
}
