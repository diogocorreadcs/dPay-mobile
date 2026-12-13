import 'dart:io';

import 'package:dpay_mobile/db/backup.dart';
import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/licenca.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

late Directory pasta;

Future<Database> bancoEmArquivo(String nome, {int? versao}) async {
  await Directory(p.dirname(p.join(pasta.path, nome))).create(recursive: true);
  final db = await abrirBanco(p.join(pasta.path, nome), versao);
  addTearDown(() async {
    if (db.isOpen) await db.close();
  });
  return db;
}

DateTime diasAtras(int dias) => DateTime.now().subtract(Duration(days: dias));

Matcher get testeEncerrado => throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', mensagemTesteEncerrado));

void main() {
  setUp(() async {
    await bancoDeTeste().then((db) => db.close()); // configura o sqflite_ffi
    pasta = await Directory.systemTemp.createTemp('dpay_licenca_');
    addTearDown(() => pasta.delete(recursive: true));
    addTearDown(() => licencaAtual = const Licenca());
  });

  test('migração v4 -> v5 cria a licença em branco e preserva os clientes', () async {
    final v4 = await bancoEmArquivo('v4.db', versao: 4);
    await ClientesRepo(v4).criar(nome: 'Ana');
    await v4.close();

    final v5 = await bancoEmArquivo('v4.db');
    expect(await v5.query('licenca'), [
      {'id': 1, 'teste_iniciado_em': null, 'teste_ultimo_acesso': null, 'migracao_decidida_em': null},
    ]);
    expect((await ClientesRepo(v5).listar()).single.nome, 'Ana');
    final oficial = await carregarLicenca(v5, teste: false);
    expect((oficial.expirado, oficial.migracaoPendente), (false, false));
  });

  test('o teste começa na primeira abertura e conta 7 dias', () async {
    final db = await bancoEmArquivo('dpay.db');
    final inicio = await carregarLicenca(db, teste: true, agora: diasAtras(3));
    expect((inicio.expirado, inicio.diasRestantes), (false, 4));
    await ClientesRepo(db).criar(nome: 'Ana'); // dentro do prazo, aceita alterações

    // Reabrir não muda o início.
    final reaberta = await carregarLicenca(db, teste: true);
    expect(reaberta.inicio, inicio.inicio);
    expect(reaberta.diasRestantes, 4);
  });

  test('depois de 7 dias bloqueia as alterações e libera consulta e backup', () async {
    final db = await bancoEmArquivo('dpay.db');
    final clienteId = await ClientesRepo(db).criar(nome: 'Ana');
    await carregarLicenca(db, teste: true, agora: diasAtras(8));
    expect(licencaAtual.expirado, isTrue);
    expect(licencaAtual.diasRestantes, 0);

    final clientes = ClientesRepo(db), recibos = RecibosRepo(db);
    await expectLater(clientes.criar(nome: 'Bia'), testeEncerrado);
    await expectLater(clientes.atualizar(clienteId, nome: 'Ana Souza'), testeEncerrado);
    await expectLater(clientes.excluir(clienteId), testeEncerrado);
    await expectLater(salvarRecibo(recibos, clienteId: clienteId), testeEncerrado);
    await expectLater(recibos.registrarAssinatura(1, ParteAssinatura.empresa, true), testeEncerrado);
    expect((await clientes.listar()).single.nome, 'Ana');
    expect(await gerarBackup(db), isNotEmpty);
  });

  test('voltar o relógio não devolve dias de teste', () async {
    final db = await bancoEmArquivo('dpay.db');
    await carregarLicenca(db, teste: true, agora: diasAtras(8)); // começou há 8 dias
    await carregarLicenca(db, teste: true); // usado hoje
    final atrasado = await carregarLicenca(db, teste: true, agora: diasAtras(6));
    expect(atrasado.expirado, isTrue);

    // Adiantar o relógio e depois voltar também não.
    final outro = await bancoEmArquivo('outro/dpay.db');
    await carregarLicenca(outro, teste: true);
    await carregarLicenca(outro, teste: true, agora: DateTime.now().add(const Duration(days: 9)));
    expect((await carregarLicenca(outro, teste: true)).expirado, isTrue);
  });

  test('reinstalar e restaurar um backup do teste volta com o prazo original', () async {
    final antigo = await bancoEmArquivo('antigo/dpay.db');
    final inicio = await carregarLicenca(antigo, teste: true, agora: diasAtras(5));
    await ClientesRepo(antigo).criar(nome: 'Ana');
    final backup = File(p.join(pasta.path, 'backup.zip'))..writeAsBytesSync(await gerarBackup(antigo));

    // App reinstalado: banco novo, teste "recomeçado" hoje.
    final novo = await bancoEmArquivo('novo/dpay.db');
    await carregarLicenca(novo, teste: true);
    final restaurado = await restaurarBackup(novo, backup.path);
    addTearDown(restaurado.close);
    final depois = await carregarLicenca(restaurado, teste: true);
    expect(depois.inicio, inicio.inicio);
    expect(depois.diasRestantes, 2);
    expect((await ClientesRepo(restaurado).listar()).single.nome, 'Ana');

    // Restaurar um backup de antes do teste também não reinicia o prazo.
    final semTeste = await bancoEmArquivo('sem-teste/dpay.db');
    final backupVelho = File(p.join(pasta.path, 'velho.zip'))..writeAsBytesSync(await gerarBackup(semTeste));
    final deNovo = await restaurarBackup(restaurado, backupVelho.path);
    addTearDown(deNovo.close);
    expect((await carregarLicenca(deNovo, teste: true)).inicio, inicio.inicio);
  });

  test('com o teste encerrado, restaurar backup é recusado', () async {
    final db = await bancoEmArquivo('dpay.db');
    await carregarLicenca(db, teste: true, agora: diasAtras(8));
    await carregarLicenca(db, teste: true);
    await expectLater(restaurarBackup(db, p.join(pasta.path, 'qualquer.zip')), testeEncerrado);
  });

  group('versão oficial sobre os dados do teste', () {
    Future<Database> dadosDoTeste() async {
      final db = await bancoEmArquivo('dpay.db');
      final id = await ClientesRepo(db).criar(nome: 'Ana');
      await salvarRecibo(RecibosRepo(db), clienteId: id, pagamentos: [pagamento(10000)]);
      await carregarLicenca(db, teste: true, agora: diasAtras(10)); // teste já encerrado
      return db;
    }

    test('pergunta uma vez e "manter" preserva tudo e libera as alterações', () async {
      final db = await dadosDoTeste();
      final oficial = await carregarLicenca(db, teste: false);
      expect((oficial.migracaoPendente, oficial.expirado), (true, false));

      await manterDadosDoTeste(db);
      expect((await carregarLicenca(db, teste: false)).migracaoPendente, isFalse);
      expect((await ClientesRepo(db).listar()).single.nome, 'Ana');
      await ClientesRepo(db).criar(nome: 'Bia');
    });

    test('"recomeçar do zero" apaga os dados, zera a numeração e guarda uma cópia', () async {
      final db = await dadosDoTeste();
      await carregarLicenca(db, teste: false);
      await recomecarDoZero(db);

      expect(await ClientesRepo(db).listar(), isEmpty);
      expect(await RecibosRepo(db).listar(), isEmpty);
      expect((await carregarLicenca(db, teste: false)).migracaoPendente, isFalse);
      expect(File(p.join(pasta.path, 'dpay-antes-de-recomecar.zip')).existsSync(), isTrue);
      final id = await ClientesRepo(db).criar(nome: 'Bia');
      expect(await salvarRecibo(RecibosRepo(db), clienteId: id), 1);
    });

    test('restaurar um backup do teste na oficial não pergunta de novo', () async {
      final teste = await dadosDoTeste();
      final backup = File(p.join(pasta.path, 'backup.zip'))..writeAsBytesSync(await gerarBackup(teste));
      final oficial = await bancoEmArquivo('oficial/dpay.db');
      await carregarLicenca(oficial, teste: false); // app oficial instalado do zero
      final restaurado = await restaurarBackup(oficial, backup.path);
      addTearDown(restaurado.close);
      final licenca = await carregarLicenca(restaurado, teste: false);
      expect((licenca.migracaoPendente, licenca.expirado), (false, false));
    });
  });

  testWidgets('com o teste encerrado, o aviso aparece no topo das abas', (tester) async {
    final db = await tester.runAsync(() async {
      final db = await abrirBanco(inMemoryDatabasePath);
      await carregarLicenca(db, teste: true, agora: diasAtras(8));
      await carregarLicenca(db, teste: true);
      return db;
    });
    addTearDown(() => tester.runAsync(db!.close));
    await tester.pumpWidget(DpayApp(db: db!));
    await esperarBanco(tester);
    expect(find.text(mensagemTesteEncerrado), findsOneWidget);

    await tester.tap(find.text('Clientes'));
    await esperarBanco(tester);
    expect(find.text(mensagemTesteEncerrado), findsOneWidget);
  });

  testWidgets('a oficial pergunta se mantém os dados do teste', (tester) async {
    final db = await tester.runAsync(() async {
      final db = await abrirBanco(inMemoryDatabasePath);
      await carregarLicenca(db, teste: true, agora: diasAtras(2));
      await carregarLicenca(db, teste: false);
      return db;
    });
    addTearDown(() => tester.runAsync(db!.close));
    await tester.pumpWidget(DpayApp(db: db!));
    await esperarBanco(tester);
    expect(find.textContaining('Notei que você usou a versão de teste'), findsOneWidget);
    expect(find.text(mensagemTesteEncerrado), findsNothing);

    await tester.tap(find.text('Manter os dados'));
    await esperarBanco(tester);
    expect(find.textContaining('Notei que você usou'), findsNothing);
    expect(licencaAtual.migracaoPendente, isFalse);
  });
}
