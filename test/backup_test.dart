import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dpay_mobile/db/backup.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/empresa_repo.dart';
import 'package:dpay_mobile/screens/configuracoes_screen.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

late Directory pasta;

/// Banco em arquivo (o backup trabalha com arquivos, não com o banco em memória).
Future<Database> bancoEmArquivo(String nome, {int? versao}) async {
  await Directory(p.dirname(p.join(pasta.path, nome))).create(recursive: true);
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

final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

/// Grava o database/dpay.db do zip em [nome] e abre só para leitura.
Future<Database> abrirDoZip(Archive zip, String nome) {
  final caminho = p.join(pasta.path, nome);
  File(caminho).writeAsBytesSync(zip.findFile('database/dpay.db')!.content);
  return openDatabase(caminho, readOnly: true, singleInstance: false);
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

  test('exportar gera um .zip com o banco validado e as imagens da empresa', () async {
    final db = await bancoEmArquivo('dpay.db');
    await inserirCliente(db, 'Ana');
    final logo = await EmpresaRepo(db).guardarImagem(prefixoLogo, 'png', png);
    await EmpresaRepo(db).salvar(nome: 'Transportes Ana', logo: logo);

    final zip = ZipDecoder().decodeBytes(await gerarBackup(db));
    expect([for (final f in zip) f.name]..sort(), ['database/dpay.db', 'media/$logo']);
    expect(zip.findFile('media/$logo')!.content, png);
    final aberto = await abrirDoZip(zip, 'exportado.db');
    expect(await nomes(aberto), ['Ana']);
    await aberto.close();
    expect(File(p.join(pasta.path, 'dpay-exportacao.db')).existsSync(), isFalse);
  });

  test('restaurar o .zip traz banco e imagens e guarda o estado anterior em dpay-antes-de-restaurar.zip', () async {
    final origem = await bancoEmArquivo('origem/dpay.db');
    await inserirCliente(origem, 'Bia');
    final logo = await EmpresaRepo(origem).guardarImagem(prefixoLogo, 'png', png);
    await EmpresaRepo(origem).salvar(nome: 'Transportes Bia', logo: logo);
    final backup = File(p.join(pasta.path, 'backup.zip'))..writeAsBytesSync(await gerarBackup(origem));

    final atual = await bancoEmArquivo('destino/dpay.db');
    await inserirCliente(atual, 'Ana');
    final novo = await restaurarBackup(atual, backup.path);
    addTearDown(novo.close);

    expect(await nomes(novo), ['Bia']);
    final empresa = EmpresaRepo(novo);
    expect((await empresa.obter()).logo, logo);
    expect(empresa.imagem(logo)!.readAsBytesSync(), png);
    final destino = p.join(pasta.path, 'destino');
    expect(Directory(p.join(destino, 'restauracao')).existsSync(), isFalse);
    expect(Directory(p.join(destino, 'media.restore-old')).existsSync(), isFalse);

    final seguranca = ZipDecoder().decodeBytes(File(p.join(destino, 'dpay-antes-de-restaurar.zip')).readAsBytesSync());
    final anterior = await abrirDoZip(seguranca, 'seguranca.db');
    expect(await nomes(anterior), ['Ana']);
    await anterior.close();
  });

  test('restaurar um .db antigo (v1) migra para a versão atual e limpa as imagens', () async {
    final antigo = await bancoEmArquivo('backup-v1.db', versao: 1);
    await inserirCliente(antigo, 'Bia');
    final backup = await comoArquivo(antigo);

    final atual = await bancoEmArquivo('dpay.db');
    await inserirCliente(atual, 'Ana');
    final logo = await EmpresaRepo(atual).guardarImagem(prefixoLogo, 'png', png);
    final novo = await restaurarBackup(atual, backup);
    addTearDown(novo.close);

    expect(atual.isOpen, isFalse);
    expect(await nomes(novo), ['Bia']);
    expect((await novo.rawQuery('PRAGMA user_version')).first.values.first, versaoDoBanco);
    final recibo = (await novo.rawQuery('SELECT nota_fiscal_emitida FROM recibos')).single;
    expect(recibo['nota_fiscal_emitida'], 0);
    expect((await EmpresaRepo(novo).obter()).nomeExibicao, 'Empresa');
    expect(EmpresaRepo(novo).imagem(logo), isNull);
  });

  test('backup inválido não toca no banco em uso', () async {
    final atual = await bancoEmArquivo('dpay.db');
    await inserirCliente(atual, 'Ana');
    final texto = File(p.join(pasta.path, 'nota.db'))..writeAsStringSync('não sou um banco');
    await expectLater(restaurarBackup(atual, texto.path), erro('compatível'));
    expect(atual.isOpen, isTrue);
    expect(await nomes(atual), ['Ana']);
  });

  test('recusa .zip com caminho para fora (../), com itens estranhos ou sem o banco', () async {
    final valido = await bancoEmArquivo('valido.db');
    final bytesBanco = File(await comoArquivo(valido)).readAsBytesSync();
    final atual = await bancoEmArquivo('dpay.db');
    await inserirCliente(atual, 'Ana');

    Future<String> zip(Map<String, List<int>> itens) async {
      final arquivo = Archive();
      itens.forEach((nome, bytes) => arquivo.addFile(ArchiveFile.bytes(nome, bytes)));
      final destino = File(p.join(pasta.path, 'malicioso.zip'));
      await destino.writeAsBytes(ZipEncoder().encodeBytes(arquivo));
      return destino.path;
    }

    for (final nome in ['../fora.png', 'media/../../fora.png', '/media/x.png', 'outro/x.png', 'media/.oculto']) {
      final caminho = await zip({'database/dpay.db': bytesBanco, nome: png});
      await expectLater(restaurarBackup(atual, caminho), erro('caminho de arquivo inválido'), reason: nome);
    }
    await expectLater(restaurarBackup(atual, await zip({'media/logo-1.png': png})), erro('não contém o banco dPay'));

    expect(atual.isOpen, isTrue);
    expect(await nomes(atual), ['Ana']);
    expect(File(p.join(p.dirname(pasta.path), 'fora.png')).existsSync(), isFalse);
    expect(Directory(p.join(pasta.path, 'restauracao')).existsSync(), isFalse);
  });

  test('se a migração falhar depois da troca, o banco e as imagens anteriores voltam', () async {
    // Passa nas verificações, mas a migração v2 quebra (a coluna já existe).
    final estranho = await bancoEmArquivo('estranho/dpay.db', versao: 1);
    await estranho.execute('ALTER TABLE recibos ADD COLUMN nota_fiscal_emitida INTEGER');
    final nova = await EmpresaRepo(estranho).guardarImagem(prefixoLogo, 'png', png);
    final backup = File(p.join(pasta.path, 'estranho.zip'));
    final arquivo = Archive()
      ..addFile(ArchiveFile.bytes('database/dpay.db', File(await comoArquivo(estranho)).readAsBytesSync()))
      ..addFile(ArchiveFile.bytes('media/$nova', png));
    backup.writeAsBytesSync(ZipEncoder().encodeBytes(arquivo));

    final atual = await bancoEmArquivo('dpay.db');
    await inserirCliente(atual, 'Ana');
    final antiga = await EmpresaRepo(atual).guardarImagem(prefixoAssinatura, 'png', png);
    await expectLater(restaurarBackup(atual, backup.path), throwsA(anything));

    expect(atual.isOpen, isFalse);
    final reaberto = await abrirBanco(atual.path);
    addTearDown(reaberto.close);
    expect(await nomes(reaberto), ['Ana']);
    expect(EmpresaRepo(reaberto).imagem(antiga), isNotNull);
    expect(EmpresaRepo(reaberto).imagem(nova), isNull);
    for (final sobra in ['dpay.db.restore-old', 'media.restore-old', 'restauracao']) {
      expect(FileSystemEntity.typeSync(p.join(pasta.path, sobra)), FileSystemEntityType.notFound, reason: sobra);
    }
  });

  group('tela Configurações', () {
    testWidgets('sem backup exportado, o status aparece em vermelho', (tester) async {
      telaAlta(tester);
      final db = (await tester.runAsync(() => bancoEmArquivo('dpay.db')))!;
      await tester.pumpWidget(
        MaterialApp(
          theme: dpayTema,
          home: ConfiguracoesScreen(db: db, aoTrocarBanco: (_) {}),
        ),
      );
      await esperarBanco(tester);
      final status = tester.widget<Text>(find.text('Nenhum backup exportado ainda.'));
      expect(status.style?.color, corErro);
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
