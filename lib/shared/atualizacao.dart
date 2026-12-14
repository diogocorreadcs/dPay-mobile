import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../db/database.dart';

/// Versão instalada. Precisa acompanhar o `version:` do pubspec.yaml (um teste confere).
const versaoApp = '1.1.0';

const _repositorio = 'diogocorreadcs/dPay-mobile';
const _erroRede = 'Não foi possível verificar atualizações. Confira a conexão e tente mais tarde.';

class Release {
  const Release({required this.versao, required this.notas, required this.link});
  final String versao; // sem o "v"
  final String notas;
  final Uri link; // o .apk da release ou, sem ele, a página da release

  bool get temApk => link.path.endsWith('.apk');
  bool get maisNova => compararVersoes(versao, versaoApp) > 0;
}

/// Compara "1.2.10" com "1.2.9" número a número; ignora o "v" inicial e sufixos como "-beta".
int compararVersoes(String a, String b) {
  List<int> partes(String v) => [
    for (final p in v.replaceFirst(RegExp('^v'), '').split(RegExp('[-+]')).first.split('.')) int.tryParse(p) ?? 0,
  ];
  final pa = partes(a), pb = partes(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// Só links https do próprio repositório: o download de um `.apk` publicado ou a página das releases.
Uri? linkSeguro(String? url) {
  final uri = url == null ? null : Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host != 'github.com' || uri.hasQuery || uri.hasFragment) {
    return null;
  }
  final caminho = uri.path;
  if (caminho.contains('..')) return null;
  final download = caminho.startsWith('/$_repositorio/releases/download/') && caminho.endsWith('.apk');
  final pagina = caminho.startsWith('/$_repositorio/releases/tag/') || caminho == '/$_repositorio/releases/latest';
  return download || pagina ? uri : null;
}

/// Lê o JSON de `releases/latest` da API do GitHub.
Release lerRelease(Map<String, dynamic> json) {
  final tag = json['tag_name'];
  if (tag is! String || tag.isEmpty) throw DpayErro(_erroRede);
  Uri? apk;
  for (final asset in (json['assets'] as List?) ?? const []) {
    final link = linkSeguro((asset as Map)['browser_download_url'] as String?);
    // A release também leva o dPay-mobile-teste.apk: a atualização oferece sempre o oficial.
    if (link != null && link.path.endsWith('.apk') && !link.path.endsWith('-teste.apk')) apk ??= link;
  }
  final link =
      apk ?? linkSeguro(json['html_url'] as String?) ?? Uri.https('github.com', '/$_repositorio/releases/latest');
  return Release(versao: tag.replaceFirst(RegExp('^v'), ''), notas: (json['body'] as String? ?? '').trim(), link: link);
}

/// Consulta a última release publicada (canal `latest`, como o desktop). Nada é baixado aqui.
Future<Release?> buscarUltimaRelease() async {
  final http = HttpClient();
  http.connectionTimeout = const Duration(seconds: 10);
  try {
    final pedido = await http.getUrl(Uri.https('api.github.com', '/repos/$_repositorio/releases/latest'));
    pedido.headers
      ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
      ..set(HttpHeaders.userAgentHeader, 'dPay-mobile/$versaoApp');
    final resposta = await pedido.close().timeout(const Duration(seconds: 10));
    final corpo = await resposta.transform(utf8.decoder).join().timeout(const Duration(seconds: 10));
    if (resposta.statusCode == 404) return null; // nenhuma release publicada ainda
    if (resposta.statusCode != 200) throw DpayErro(_erroRede);
    return lerRelease(jsonDecode(corpo) as Map<String, dynamic>);
  } on DpayErro {
    rethrow;
  } catch (_) {
    throw DpayErro(_erroRede);
  } finally {
    http.close(force: true);
  }
}

/// Verificação automática (AtualizacaoAgendada.kt): às 10h, 15h e 19h, só no Wi-Fi, notifica se houver
/// versão nova. Aqui só a permissão de notificação do Android 13+.
const _canalAvisos = MethodChannel('dpay/avisos');

/// Fora do Android (testes) ou sem a ponte nativa, conta como permitido para não mostrar o aviso.
Future<bool> notificacoesPermitidas() async {
  try {
    return await _canalAvisos.invokeMethod<bool>('permitidas') ?? true;
  } catch (_) {
    return true;
  }
}

/// Abre o pedido do sistema (ou as configurações do app, se o usuário já recusou antes).
Future<bool> pedirNotificacoes() async {
  try {
    return await _canalAvisos.invokeMethod<bool>('pedir') ?? false;
  } catch (_) {
    return false;
  }
}
