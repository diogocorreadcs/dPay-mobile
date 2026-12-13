import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'backup.dart';
import 'database.dart';

/// Build de teste: `flutter build apk --dart-define=DPAY_TESTE=true` (veja docs/PLAN_DPAY.md).
const modoTeste = bool.fromEnvironment('DPAY_TESTE');
const diasDeTeste = 7;
const mensagemTesteEncerrado =
    'O período de teste de $diasDeTeste dias terminou. Fale com o desenvolvedor para receber a versão oficial.';

/// Situação da licença, lida do banco na abertura e depois de cada restauração.
class Licenca {
  const Licenca({this.teste = false, this.inicio, this.ultimoAcesso, this.migracaoPendente = false});

  /// Este APK é o de teste.
  final bool teste;
  final DateTime? inicio;

  /// Maior data já vista pelo app: atrasar o relógio não devolve dias de teste.
  final DateTime? ultimoAcesso;

  /// Versão oficial aberta sobre dados que vieram do teste, sem a escolha "manter ou recomeçar".
  final bool migracaoPendente;

  // Conta também com o app aberto há dias; o relógio atrasado não volta antes do último acesso.
  Duration get _usado {
    final agora = DateTime.now().toUtc();
    return (agora.isAfter(ultimoAcesso!) ? agora : ultimoAcesso!).difference(inicio!);
  }

  bool get expirado => teste && inicio != null && _usado >= const Duration(days: diasDeTeste);

  /// Dias de teste restantes (arredondado para cima; 0 quando expirado).
  int get diasRestantes {
    if (!teste || inicio == null) return 0;
    final resta = const Duration(days: diasDeTeste) - _usado;
    return resta.isNegative ? 0 : (resta.inMinutes / Duration.minutesPerDay).ceil();
  }
}

/// Licença em uso pelo app inteiro. Fora do build de teste nunca bloqueia (padrão dos testes).
Licenca licencaAtual = const Licenca();

/// Recusa alterações quando o teste terminou. Chamado no começo de cada escrita dos repositórios.
void exigirLicencaAtiva() {
  if (licencaAtual.expirado) throw DpayErro(mensagemTesteEncerrado);
}

DateTime? _data(Object? v) => v == null ? null : DateTime.parse(v as String);

/// Lê (e no teste, inicia e atualiza) a licença guardada no banco, e a deixa em [licencaAtual].
/// A data de início fica no banco, então vai junto no backup e volta numa restauração.
Future<Licenca> carregarLicenca(Database db, {bool teste = modoTeste, DateTime? agora}) async {
  agora = (agora ?? DateTime.now()).toUtc();
  final linha = (await db.query('licenca', where: 'id = 1')).first;
  var inicio = _data(linha['teste_iniciado_em']);
  var ultimo = _data(linha['teste_ultimo_acesso']);
  if (teste) {
    inicio ??= agora;
    if (ultimo == null || agora.isAfter(ultimo)) ultimo = agora;
    if (ultimo.isBefore(inicio)) ultimo = inicio;
    await db.update('licenca', {
      'teste_iniciado_em': inicio.toIso8601String(),
      'teste_ultimo_acesso': ultimo.toIso8601String(),
    }, where: 'id = 1');
  }
  return licencaAtual = Licenca(
    teste: teste,
    inicio: inicio,
    ultimoAcesso: ultimo,
    migracaoPendente: !teste && inicio != null && linha['migracao_decidida_em'] == null,
  );
}

/// Linha da licença antes de uma restauração (para [mesclarLicenca]).
Future<Map<String, Object?>> lerLicenca(Database db) async => (await db.query('licenca', where: 'id = 1')).first;

/// Depois de restaurar: o início do teste fica o mais antigo e o último acesso o mais recente entre o
/// banco anterior e o backup. Restaurar um backup antigo ou de outra versão não reinicia o prazo.
/// Na versão oficial, restaurar um backup do teste já conta como "manter os dados".
Future<void> mesclarLicenca(Database novo, Map<String, Object?> antes, {bool teste = modoTeste}) async {
  final depois = await lerLicenca(novo);
  String? extremo(String coluna, bool menor) {
    final a = antes[coluna] as String?, b = depois[coluna] as String?;
    if (a == null || b == null) return a ?? b;
    return (DateTime.parse(a).isBefore(DateTime.parse(b)) == menor) ? a : b;
  }

  await novo.update('licenca', {
    'teste_iniciado_em': extremo('teste_iniciado_em', true),
    'teste_ultimo_acesso': extremo('teste_ultimo_acesso', false),
    'migracao_decidida_em':
        antes['migracao_decidida_em'] ?? depois['migracao_decidida_em'] ?? (teste ? null : agoraIso()),
  }, where: 'id = 1');
}

/// Versão oficial sobre dados do teste: "manter" só registra a escolha.
Future<void> manterDadosDoTeste(Database db) async {
  await db.update('licenca', {'migracao_decidida_em': agoraIso()}, where: 'id = 1');
  licencaAtual = const Licenca();
}

/// Versão oficial sobre dados do teste: "recomeçar do zero" apaga clientes, recibos, pagamentos,
/// perfil e imagens, e zera a numeração. Antes guarda tudo em `dpay-antes-de-recomecar.zip`.
Future<void> recomecarDoZero(Database db) async {
  await File(p.join(p.dirname(db.path), 'dpay-antes-de-recomecar.zip'))
      .writeAsBytes(await gerarBackup(db), flush: true);
  await db.transaction((txn) async {
    await txn.delete('recibo_pagamentos');
    await txn.delete('recibos');
    await txn.delete('clientes');
    await txn.rawDelete("DELETE FROM sqlite_sequence WHERE name IN ('clientes', 'recibos', 'recibo_pagamentos')");
    await txn.update('empresa', {
      'nome_fantasia': '',
      'razao_social': '',
      'cnpj': '',
      'telefone': '',
      'logo_path': null,
      'assinatura_empresa_path': null,
      'updated_at': agoraIso(),
    }, where: 'id = 1');
    await txn.update('licenca', {'migracao_decidida_em': agoraIso()}, where: 'id = 1');
  });
  final midia = Directory(p.join(p.dirname(db.path), 'media'));
  if (await midia.exists()) await midia.delete(recursive: true);
  licencaAtual = const Licenca();
}
