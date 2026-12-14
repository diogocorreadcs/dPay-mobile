import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../db/database.dart';

// Ativação por chave do app oficial (o de teste não tem). Formato e arquitetura em docs/ATIVACAO.md;
// o mesmo formato está em servidor/src/chave.js.

/// Servidor de ativação e chave pública ECDSA P-256 (SPKI em base64): vêm do `.env` no build.
/// Variáveis (e não const) só para os testes trocarem.
String urlAtivacao = const String.fromEnvironment('DPAY_ATIVACAO_URL');
String chavePublicaAtivacao = const String.fromEnvironment('DPAY_ATIVACAO_CHAVE');

const alfabetoChave = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'; // Base32 de Crockford: sem I, L, O e U
final primoP = BigInt.from(65521);
final primoQ = BigInt.from(65519);

/// Ponte nativa (Ativacao.kt): aparelho, Wi-Fi e conferência da assinatura.
const canalAtivacao = MethodChannel('dpay/ativacao');

/// POST do JSON; devolve o status e o corpo. Trocável nos testes.
@visibleForTesting
Future<(int, Map<String, dynamic>)> Function(Uri, Map<String, Object?>) enviarAtivacao = _enviar;

/// Maiúsculas, sem espaços e hífens; O vira 0 e I/L viram 1 (leitura de Crockford).
String normalizarChave(String texto) =>
    texto.toUpperCase().replaceAll(RegExp(r'[\s-]'), '').replaceAll('O', '0').replaceAll(RegExp('[IL]'), '1');

/// 16 caracteres do alfabeto formando um número N de 80 bits (base 32) múltiplo de 65521 e de 65519.
bool chaveValida(String texto) {
  final chave = normalizarChave(texto);
  if (chave.length != 16) return false;
  var n = BigInt.zero;
  for (final c in chave.split('')) {
    final v = alfabetoChave.indexOf(c);
    if (v < 0) return false;
    n = (n << 5) | BigInt.from(v);
  }
  return n > BigInt.zero && n % primoP == BigInt.zero && n % primoQ == BigInt.zero;
}

/// XXXX-XXXX-XXXX-XXXX (com o que já foi digitado, para a máscara do campo).
String exibirChave(String texto) {
  final chave = normalizarChave(texto).split('').where(alfabetoChave.contains).take(16).join();
  return [for (var i = 0; i < chave.length; i += 4) chave.substring(i, i + 4 > chave.length ? chave.length : i + 4)]
      .join('-');
}

String mensagemAtivacao(String chave, String aparelho) => 'dpay-ativacao-v1|${normalizarChave(chave)}|$aparelho';

File _arquivo(String pasta) => File(p.join(pasta, 'ativacao.json'));

/// O app oficial está ativado neste aparelho? Lê `ativacao.json` (ao lado do banco, fora do backup) e
/// confere, sem rede, que o aparelho é o mesmo e que a assinatura do servidor vale. Qualquer falha = não.
Future<bool> ativacaoValida(String pasta) async {
  try {
    final arquivo = _arquivo(pasta);
    if (!await arquivo.exists()) return false;
    final dados = jsonDecode(await arquivo.readAsString()) as Map<String, dynamic>;
    final chave = dados['chave'] as String, assinatura = dados['assinatura'] as String;
    final aparelho = await canalAtivacao.invokeMethod<String>('aparelho');
    if (aparelho == null || dados['aparelho'] != aparelho || !chaveValida(chave)) return false;
    return await _assinaturaConfere(mensagemAtivacao(chave, aparelho), assinatura);
  } catch (_) {
    return false;
  }
}

Future<bool> _assinaturaConfere(String mensagem, String assinatura) async =>
    chavePublicaAtivacao.isNotEmpty &&
    (await canalAtivacao.invokeMethod<bool>('verificar', {
          'mensagem': mensagem,
          'assinatura': assinatura,
          'chavePublica': chavePublicaAtivacao,
        }) ??
        false);

const _erroRede = 'Não foi possível falar com o servidor de ativação. Confira o Wi-Fi e tente de novo.';
const erroFormatoChave = 'Código inválido. Confira os 16 caracteres enviados pelo administrador.';

/// Ativa o código neste aparelho: exige Wi-Fi, registra no servidor (que prende o código a um único
/// aparelho) e grava a ativação assinada. Lança [DpayErro] com a mensagem para a tela.
Future<void> ativar(String texto, String pasta) async {
  if (!chaveValida(texto)) throw DpayErro(erroFormatoChave);
  if (urlAtivacao.isEmpty || chavePublicaAtivacao.isEmpty) {
    throw DpayErro('A ativação não está configurada nesta versão. Fale com o administrador.');
  }
  final wifi = await canalAtivacao.invokeMethod<bool>('noWifi') ?? false;
  if (!wifi) {
    throw DpayErro('Conecte o celular a uma rede Wi-Fi para ativar. A ativação não é feita pelos dados móveis.');
  }
  final aparelho = (await canalAtivacao.invokeMethod<String>('aparelho'))!;
  final chave = normalizarChave(texto);
  final int status;
  final Map<String, dynamic> corpo;
  try {
    (status, corpo) = await enviarAtivacao(Uri.parse('$urlAtivacao/v1/ativar'), {'chave': chave, 'aparelho': aparelho});
  } catch (_) {
    throw DpayErro(_erroRede);
  }
  switch ((status, corpo['erro'])) {
    case (200, _):
      break;
    case (_, 'inexistente'):
      throw DpayErro('Este código não existe. Confira com o administrador.');
    case (_, 'outro_aparelho'):
      throw DpayErro('Este código já foi ativado em outro aparelho. Cada código vale para um único celular.');
    case (_, 'revogada'):
      throw DpayErro('Este código foi cancelado. Fale com o administrador.');
    case (_, 'formato'):
      throw DpayErro(erroFormatoChave);
    default:
      throw DpayErro(_erroRede);
  }
  final assinatura = corpo['assinatura'];
  if (assinatura is! String || !await _assinaturaConfere(mensagemAtivacao(chave, aparelho), assinatura)) {
    throw DpayErro('A resposta do servidor de ativação não confere. Tente de novo mais tarde.');
  }
  final arquivo = _arquivo(pasta);
  final temporario = File('${arquivo.path}.tmp');
  await temporario.writeAsString(jsonEncode({'chave': chave, 'aparelho': aparelho, 'assinatura': assinatura}));
  await temporario.rename(arquivo.path);
}

Future<(int, Map<String, dynamic>)> _enviar(Uri url, Map<String, Object?> dados) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final pedido = await http.postUrl(url);
    pedido.headers.contentType = ContentType.json;
    pedido.write(jsonEncode(dados));
    final resposta = await pedido.close().timeout(const Duration(seconds: 15));
    final texto = await resposta.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
    final corpo = texto.isEmpty ? null : jsonDecode(texto);
    return (resposta.statusCode, corpo is Map<String, dynamic> ? corpo : <String, dynamic>{});
  } finally {
    http.close(force: true);
  }
}
