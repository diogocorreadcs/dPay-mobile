import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'database.dart';
import 'licenca.dart';

/// Porte do backupService do desktop: `.zip` com `database/dpay.db` e `media/` (o mobile ainda não tem PDFs).
const limiteBackupBytes = 50 * 1024 * 1024;
const _tabelasObrigatorias = ['clientes', 'recibos', 'recibo_pagamentos'];
const _incompativel = 'O arquivo selecionado não contém um banco dPay compatível.';
const _integridade = 'O banco do backup não passou na verificação de integridade.';
const _excedeLimite = 'O backup excede o limite de 50 MB.';
const _caminhoInvalido = 'O backup contém um caminho de arquivo inválido.';
const _cabecalhoSqlite = 'SQLite format 3\u0000';

/// As verificações antes de exportar ou restaurar: tamanho e cabeçalho, abertura somente leitura,
/// integridade, tabelas, versão do schema e chaves estrangeiras. Lança [DpayErro].
Future<void> validarBackup(String caminho) async {
  final arquivo = File(caminho);
  final tamanho = await arquivo.length();
  if (tamanho > limiteBackupBytes) throw DpayErro(_excedeLimite);
  final cabecalho = await arquivo.openRead(0, 16).expand((b) => b).toList();
  if (String.fromCharCodes(cabecalho) != _cabecalhoSqlite) throw DpayErro(_incompativel);

  Database? candidato;
  try {
    candidato = await openDatabase(caminho, readOnly: true, singleInstance: false);
    final integridade = await candidato.rawQuery('PRAGMA integrity_check');
    if (integridade.first.values.first != 'ok') throw DpayErro(_integridade);
    final tabelas = await candidato.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'");
    final nomes = {for (final t in tabelas) t['name']};
    if (!_tabelasObrigatorias.every(nomes.contains)) throw DpayErro(_incompativel);
    final versao = (await candidato.rawQuery('PRAGMA user_version')).first.values.first as int;
    if (versao > versaoDoBanco) {
      throw DpayErro('Este backup é de uma versão mais nova do dPay. Atualize o aplicativo antes de restaurar.');
    }
    if (versao < 1) throw DpayErro(_incompativel);
    if ((await candidato.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw DpayErro('O banco do backup tem pagamentos ou recibos sem vínculo.');
    }
  } on DatabaseException {
    throw DpayErro(_integridade);
  } finally {
    await candidato?.close();
  }
}

/// Backup `.zip` pronto para o "Salvar como": `database/dpay.db` (cópia validada do banco em uso) e `media/`.
Future<Uint8List> gerarBackup(Database db) async {
  await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)'); // traz para o .db o que estiver no -wal
  final copia = p.join(p.dirname(db.path), 'dpay-exportacao.db');
  try {
    await File(db.path).copy(copia);
    await validarBackup(copia);
    return await _zipar(copia, _pastaMidia(db.path));
  } finally {
    await _apagar(copia);
  }
}

/// Troca o banco e a pasta media/ em uso pelo backup em [arquivo] (`.zip` ou `.db` antigo, reconhecido
/// pelos primeiros bytes) e devolve a conexão nova, já migrada. Antes, guarda o estado atual em
/// `dpay-antes-de-restaurar.zip`. Se a troca falhar, banco e imagens anteriores voltam, o erro é
/// relançado e [atual] fica fechado: reabra com `abrirBanco(atual.path)`.
Future<Database> restaurarBackup(Database atual, String arquivo) async {
  exigirLicencaAtiva();
  final caminho = atual.path;
  final pasta = p.dirname(caminho);
  final midia = _pastaMidia(caminho);
  final preparo = Directory(p.join(pasta, 'restauracao'));
  if (await preparo.exists()) await preparo.delete(recursive: true);
  final dbPreparado = p.join(preparo.path, 'dpay.db');
  final midiaPreparada = Directory(p.join(preparo.path, 'media'));
  await midiaPreparada.create(recursive: true);
  try {
    await _extrair(arquivo, dbPreparado, midiaPreparada.path);
    await validarBackup(dbPreparado);

    final licencaAntes = await lerLicenca(atual);
    await atual.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    await File(p.join(pasta, 'dpay-antes-de-restaurar.zip')).writeAsBytes(await _zipar(caminho, midia), flush: true);
    await atual.close();

    final dbAntigo = '$caminho.restore-old';
    final midiaAntiga = '$midia.restore-old';
    await _apagar(dbAntigo);
    if (await Directory(midiaAntiga).exists()) await Directory(midiaAntiga).delete(recursive: true);
    var dbTrocado = false, midiaMovida = false, midiaNova = false;
    try {
      await _apagarAuxiliares(caminho);
      await File(caminho).rename(dbAntigo);
      await File(dbPreparado).rename(caminho);
      dbTrocado = true;
      if (await Directory(midia).exists()) {
        await Directory(midia).rename(midiaAntiga);
        midiaMovida = true;
      }
      await midiaPreparada.rename(midia);
      midiaNova = true;
      final novo = await abrirBanco(caminho); // roda as migrações de um backup antigo
      await mesclarLicenca(novo, licencaAntes); // restaurar não reinicia o prazo do teste
      await _apagar(dbAntigo);
      if (midiaMovida) await Directory(midiaAntiga).delete(recursive: true);
      return novo;
    } catch (_) {
      await _apagarAuxiliares(caminho);
      if (dbTrocado) await _apagar(caminho);
      if (await File(dbAntigo).exists()) await File(dbAntigo).rename(caminho);
      if (midiaNova) await Directory(midia).delete(recursive: true);
      if (midiaMovida) await Directory(midiaAntiga).rename(midia);
      rethrow;
    }
  } finally {
    if (await preparo.exists()) await preparo.delete(recursive: true);
  }
}

/// O que um backup contém, para a conferência antes de restaurar.
typedef ResumoBackup = ({int clientes, int recibos, int pagamentos, int itensCatalogo, int imagens});

/// Abre o backup em [arquivo] numa pasta à parte, valida e conta o conteúdo sem mexer no banco em uso.
Future<ResumoBackup> resumirBackup(Database atual, String arquivo) async {
  final preparo = Directory(p.join(p.dirname(atual.path), 'conferencia'));
  if (await preparo.exists()) await preparo.delete(recursive: true);
  final banco = p.join(preparo.path, 'dpay.db');
  final midia = Directory(p.join(preparo.path, 'media'));
  await midia.create(recursive: true);
  try {
    await _extrair(arquivo, banco, midia.path);
    await validarBackup(banco);
    return await contarDados(banco, imagens: await midia.list().length);
  } finally {
    if (await preparo.exists()) await preparo.delete(recursive: true);
  }
}

/// Quantidades de um banco dPay (o em uso ou o de um backup). O catálogo não existe antes da v7.
Future<ResumoBackup> contarDados(String caminho, {int imagens = 0}) async {
  final db = await openDatabase(caminho, readOnly: true, singleInstance: false);
  try {
    Future<int> contar(String tabela) async =>
        (await db.rawQuery('SELECT COUNT(*) AS n FROM $tabela')).first['n'] as int;
    final temCatalogo = (await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'catalogo_itens'",
    )).isNotEmpty;
    return (
      clientes: await contar('clientes'),
      recibos: await contar('recibos'),
      pagamentos: await contar('recibo_pagamentos'),
      itensCatalogo: temCatalogo ? await contar('catalogo_itens') : 0,
      imagens: imagens,
    );
  } finally {
    await db.close();
  }
}

String _pastaMidia(String caminhoBanco) => p.join(p.dirname(caminhoBanco), 'media');

Future<Uint8List> _zipar(String banco, String midia) async {
  final zip = Archive()..addFile(ArchiveFile.bytes('database/dpay.db', await File(banco).readAsBytes()));
  if (await Directory(midia).exists()) {
    await for (final item in Directory(midia).list()) {
      if (item is File) zip.addFile(ArchiveFile.bytes('media/${p.basename(item.path)}', await item.readAsBytes()));
    }
  }
  return ZipEncoder().encodeBytes(zip);
}

/// Copia o banco e as imagens do backup para [destinoDb] e [destinoMidia]. Um `.zip` passa antes pelas
/// checagens do desktop (itens demais, caminho inválido, tamanho descompactado); um `.db` vem sem imagens.
Future<void> _extrair(String arquivo, String destinoDb, String destinoMidia) async {
  final origem = File(arquivo);
  if (await origem.length() > limiteBackupBytes) throw DpayErro(_excedeLimite);
  final inicio = await origem.openRead(0, 16).expand((b) => b).toList();
  if (String.fromCharCodes(inicio) == _cabecalhoSqlite) {
    await origem.copy(destinoDb);
    return;
  }
  if (inicio.length < 4 || String.fromCharCodes(inicio.take(4)) != 'PK\u0003\u0004') throw DpayErro(_incompativel);

  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(await origem.readAsBytes());
  } on Exception {
    throw DpayErro(_incompativel);
  }
  if (zip.length > 10000) throw DpayErro('O backup contém itens demais.');
  var total = 0;
  var temBanco = false;
  for (final item in zip) {
    final nome = item.name.replaceAll('\\', '/');
    if (!item.isFile) {
      if (nome == 'database/' || nome == 'media/') continue;
      throw DpayErro(_caminhoInvalido);
    }
    final imagem = nome.startsWith('media/') ? nome.substring(6) : null;
    final valido =
        nome == 'database/dpay.db' ||
        (imagem != null && imagem.isNotEmpty && p.basename(imagem) == imagem && !imagem.startsWith('.'));
    if (!valido) throw DpayErro(_caminhoInvalido);
    temBanco |= nome == 'database/dpay.db';
    total += item.size; // o archive não descompacta além do tamanho declarado
    if (total > limiteBackupBytes) throw DpayErro(_excedeLimite);
  }
  if (!temBanco) throw DpayErro('O backup não contém o banco dPay.');
  for (final item in zip) {
    if (!item.isFile) continue;
    final nome = item.name.replaceAll('\\', '/');
    final destino = nome == 'database/dpay.db' ? destinoDb : p.join(destinoMidia, nome.substring(6));
    await File(destino).writeAsBytes(item.content, flush: true);
  }
}

Future<void> _apagarAuxiliares(String caminho) async {
  for (final sufixo in ['-wal', '-shm', '-journal']) {
    await _apagar('$caminho$sufixo');
  }
}

Future<void> _apagar(String caminho) async {
  final arquivo = File(caminho);
  if (await arquivo.exists()) await arquivo.delete();
}

// A data do último backup fica fora do banco, como o backup-metadata.json do desktop,
// para não se perder quando um backup é restaurado.
File _metadados(Database db) => File(p.join(p.dirname(db.path), 'backup-metadata.json'));

/// Dias sem backup até o lembrete aparecer (âmbar) e até virar alerta (vermelho).
const diasLembreteBackup = 7;
const diasAlertaBackup = 30;

Future<DateTime?> ultimoBackup(Database db) async {
  final arquivo = _metadados(db);
  if (!await arquivo.exists()) return null;
  try {
    final dados = jsonDecode(await arquivo.readAsString()) as Map<String, dynamic>;
    return DateTime.parse(dados['lastExportedAt'] as String).toLocal();
  } catch (_) {
    throw DpayErro('O registro local do último backup está inválido.');
  }
}

Future<void> registrarBackup(Database db) async {
  final arquivo = _metadados(db);
  final temporario = File('${arquivo.path}.tmp');
  await temporario.writeAsString(jsonEncode({'lastExportedAt': DateTime.now().toUtc().toIso8601String()}));
  await temporario.rename(arquivo.path);
}
