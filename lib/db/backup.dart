import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'database.dart';

/// Porte do backupService do desktop, só com o .db (o mobile ainda não tem imagens nem PDFs).
const limiteBackupBytes = 50 * 1024 * 1024;
const _tabelasObrigatorias = ['clientes', 'recibos', 'recibo_pagamentos'];
const _incompativel = 'O arquivo selecionado não contém um banco dPay compatível.';
const _integridade = 'O banco do backup não passou na verificação de integridade.';
const _excedeLimite = 'O backup excede o limite de 50 MB.';

/// As verificações antes de exportar ou restaurar: tamanho e cabeçalho, abertura somente leitura,
/// integridade, tabelas, versão do schema e chaves estrangeiras. Lança [DpayErro].
Future<void> validarBackup(String caminho) async {
  final arquivo = File(caminho);
  final tamanho = await arquivo.length();
  if (tamanho > limiteBackupBytes) throw DpayErro(_excedeLimite);
  final cabecalho = await arquivo.openRead(0, 16).expand((b) => b).toList();
  if (String.fromCharCodes(cabecalho) != 'SQLite format 3\u0000') throw DpayErro(_incompativel);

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

/// Cópia validada do banco em uso, pronta para o "Salvar como".
Future<Uint8List> gerarBackup(Database db) async {
  await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)'); // traz para o .db o que estiver no -wal
  final copia = p.join(p.dirname(db.path), 'dpay-exportacao.db');
  try {
    await File(db.path).copy(copia);
    await validarBackup(copia);
    return await File(copia).readAsBytes();
  } finally {
    await _apagar(copia);
  }
}

/// Troca o banco em uso pelo backup em [candidato] e devolve a conexão nova (já migrada).
/// Guarda antes `dpay-antes-de-restaurar.db`. Se a troca falhar, essa cópia volta para o lugar,
/// o erro é relançado e [atual] fica fechado: reabra com `abrirBanco(atual.path)`.
Future<Database> restaurarBackup(Database atual, String candidato) async {
  await validarBackup(candidato);
  final caminho = atual.path;
  final seguranca = p.join(p.dirname(caminho), 'dpay-antes-de-restaurar.db');
  final temporario = '$caminho.tmp';
  await atual.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
  await File(caminho).copy(seguranca);
  await atual.close();
  try {
    await File(candidato).copy(temporario);
    await _apagarAuxiliares(caminho);
    await File(temporario).rename(caminho);
    return await abrirBanco(caminho); // roda as migrações de um backup antigo
  } catch (_) {
    await _apagar(temporario);
    await _apagarAuxiliares(caminho);
    await File(seguranca).copy(caminho);
    rethrow;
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
