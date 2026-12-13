import 'dart:io';

import 'package:dpay_mobile/db/backup.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/screens/empresa_screen.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

late Directory pasta;

/// Banco em arquivo (o backup trabalha com arquivos, não com o banco em memória).
Future<Database> bancoEmArquivo(String nome, {int? versao}) async {
  final db = await abrirBanco(p.join(pasta.path, nome), versao);
  addTearDown(() async {
    if (db.isOpen) await db.close();
  });
  return db;
}

Future<void> inserirCliente(Database db, String nome) async {
  final id = await db.rawInsert('INSERT INTO clientes (nome, created_at, updated_at) VALUES (?, ?, ?)', [
    nome,
    agoraIso(),
    agoraIso(),
  ]);
  await db.rawInsert('INSERT INTO recibos (cliente_id, descricao, valor_total, criado_em) VALUES (?, ?, ?, ?)', [
    id,
    'Transporte escolar',
    30000,
    agoraIso(),
  ]);
}

Future<List<String>> nomes(Database db) async => [
  for (final r in await db.rawQuery('SELECT nome FROM clientes ORDER BY id')) r['nome'] as String,
];

/// Fecha o banco e devolve o caminho, para usar o arquivo como backup.
Future<String> comoArquivo(Database db) async {
  await db.close();
  return db.path;
}

Matcher erro(String trecho) => throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', contains(trecho)));

void main() {
  setUp(() async {
    await bancoDeTeste().then((db) => db.close()); // configura o sqflite_ffi
    pasta = await Directory.systemTemp.createTemp('dpay_backup_');
    addTearDown(() => pasta.delete(recursive: true));
  });

  group('validação', () {
    test('recusa arquivo que não é SQLite e arquivo vazio', () async {
      final texto = File(p.join(pasta.path, 'nota.db'))..writeAsStringSync('não sou um banco');
      final vazio = File(p.join(pasta.path, 'vazio.db'))..writeAsBytesSync([]);
      await expectLater(validarBackup(texto.path), erro('não contém um banco dPay compatível'));
      await expectLater(validarBackup(vazio.path), erro('não contém um banco dPay compatível'));
    });

    test('recusa SQLite sem as tabelas do dPay', () async {
      final outro = await openDatabase(p.join(pasta.path, 'outro.db'), version: 1);
      await outro.execute('CREATE TABLE notas (id INTEGER PRIMARY KEY)');
      await expectLater(validarBackup(await comoArquivo(outro)), erro('não contém um banco dPay compatível'));
    });

    test('recusa banco corrompido', () async {
      final db = await bancoEmArquivo('corrompido.db');
      for (var i = 0; i < 200; i++) {
        await inserirCliente(db, 'Cliente $i');
      }
      final arquivo = File(await comoArquivo(db));
      final bytes = arquivo.readAsBytesSync();
      bytes.fillRange(4096, bytes.length, 0xFF); // mantém o cabeçalho e estraga as páginas seguintes
      arquivo.writeAsBytesSync(bytes);
      await expectLater(validarBackup(arquivo.path), erro('verificação de integridade'));
    });

    test('recusa backup de uma versão mais nova', () async {
      final db = await bancoEmArquivo('novo.db');
      await db.execute('PRAGMA user_version = ${versaoDoBanco + 1}');
      await expectLater(validarBackup(await comoArquivo(db)), erro('versão mais nova'));
    });

    test('recusa pagamento sem recibo', () async {
      final db = await bancoEmArquivo('orfao.db');
      await db.execute('PRAGMA foreign_keys = OFF');
      await db.rawInsert(
        "INSERT INTO recibo_pagamentos (recibo_id, data_pagamento, valor, forma_pagamento) VALUES (99, '2026-03-05', 100, 'Pix')",
      );
      await expectLater(validarBackup(await comoArquivo(db)), erro('sem vínculo'));
    });
  });

  test('exportar devolve uma cópia válida com os dados', () async {
    final db = await bancoEmArquivo('dpay.db');
    await inserirCliente(db, 'Ana');
    final copia = File(p.join(pasta.path, 'exportado.db'))..writeAsBytesSync(await gerarBackup(db));
    await validarBackup(copia.path);
    final aberto = await openDatabase(copia.path, readOnly: true, singleInstance: false);
    expect(await nomes(aberto), ['Ana']);
    await aberto.close();
    expect(File(p.join(pasta.path, 'dpay-exportacao.db')).existsSync(), isFalse);
  });

  test('restaurar um backup v1 migra para a versão atual e guarda a cópia de segurança', () async {
    final antigo = await bancoEmArquivo('backup-v1.db', versao: 1);
    await inserirCliente(antigo, 'Bia');
    final backup = await comoArquivo(antigo);

    final atual = await bancoEmArquivo('dpay.db');
    await inserirCliente(atual, 'Ana');
    final novo = await restaurarBackup(atual, backup);
    addTearDown(novo.close);

    expect(atual.isOpen, isFalse);
    expect(await nomes(novo), ['Bia']);
    expect((await novo.rawQuery('PRAGMA user_version')).first.values.first, versaoDoBanco);
    final recibo = (await novo.rawQuery('SELECT nota_fiscal_emitida FROM recibos')).single;
    expect(recibo['nota_fiscal_emitida'], 0);

    final seguranca = await openDatabase(
      p.join(pasta.path, 'dpay-antes-de-restaurar.db'),
      readOnly: true,
      singleInstance: false,
    );
    expect(await nomes(seguranca), ['Ana']);
    await seguranca.close();
  });

  test('backup inválido não toca no banco em uso', () async {
    final atual = await bancoEmArquivo('dpay.db');
    await inserirCliente(atual, 'Ana');
    final texto = File(p.join(pasta.path, 'nota.db'))..writeAsStringSync('não sou um banco');
    await expectLater(restaurarBackup(atual, texto.path), erro('compatível'));
    expect(atual.isOpen, isTrue);
    expect(await nomes(atual), ['Ana']);
  });

  test('se a migração falhar depois da troca, o banco anterior volta', () async {
    // Passa nas verificações, mas a migração v2 quebra (a coluna já existe).
    final estranho = await bancoEmArquivo('backup-estranho.db', versao: 1);
    await estranho.execute('ALTER TABLE recibos ADD COLUMN nota_fiscal_emitida INTEGER');
    final backup = await comoArquivo(estranho);

    final atual = await bancoEmArquivo('dpay.db');
    await inserirCliente(atual, 'Ana');
    await expectLater(restaurarBackup(atual, backup), throwsA(anything));

    expect(atual.isOpen, isFalse);
    final reaberto = await abrirBanco(atual.path);
    addTearDown(reaberto.close);
    expect(await nomes(reaberto), ['Ana']);
    expect(File('${atual.path}.tmp').existsSync(), isFalse);
  });

  group('tela Empresa', () {
    testWidgets('sem backup exportado, o status aparece em âmbar', (tester) async {
      telaAlta(tester);
      final db = (await tester.runAsync(() => bancoEmArquivo('dpay.db')))!;
      await tester.pumpWidget(
        MaterialApp(
          theme: dpayTema,
          home: EmpresaScreen(db: db, aoTrocarBanco: (_) {}),
        ),
      );
      await esperarBanco(tester);
      final status = tester.widget<Text>(find.text('Nenhum backup exportado ainda.'));
      expect(status.style?.color, corPendente);
      expect(find.text('Exportar backup'), findsOneWidget);
      expect(find.text('Restaurar backup'), findsOneWidget);
    });

    test('mostra a data registrada do último backup', () async {
      final db = await bancoEmArquivo('dpay.db');
      expect(await ultimoBackup(db), isNull);
      await registrarBackup(db);
      expect(DateTime.now().difference((await ultimoBackup(db))!).inMinutes, 0);
    });
  });
}
