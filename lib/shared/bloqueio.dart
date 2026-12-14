import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../db/database.dart';
import 'ativacao.dart';
import 'preferencias.dart';

// Bloqueio opcional na abertura do app (Ajustes): PIN de 4 a 6 dígitos e, se o aparelho tiver,
// digital ou rosto. Fica em preferencias.json (fora do backup) e é independente da ativação.

const canalBloqueio = MethodChannel('dpay/bloqueio');

bool get bloqueioAtivo => pinResumo != null;

/// Tentativas erradas seguidas antes de esperar [esperaBloqueio].
const tentativasPin = 5;
const esperaBloqueio = Duration(seconds: 30);

final _pinValido = RegExp(r'^\d{4,6}$');

Future<String> _resumo(String sal, String pin) async =>
    (await canalBloqueio.invokeMethod<String>('resumo', {'texto': '$sal|$pin'}))!;

/// Liga o bloqueio (ou troca o PIN). Sal novo a cada PIN.
Future<void> definirPin(String pin) async {
  if (!_pinValido.hasMatch(pin)) throw DpayErro('O PIN precisa ter de 4 a 6 números.');
  final aleatorio = Random.secure();
  final sal = base64Url.encode(List.generate(16, (_) => aleatorio.nextInt(256)));
  pinResumo = await _resumo(sal, pin);
  pinSal = sal;
  await salvarPreferencias();
}

Future<bool> conferirPin(String pin) async =>
    pinResumo != null && _pinValido.hasMatch(pin) && await _resumo(pinSal, pin) == pinResumo;

Future<void> desativarBloqueio() async {
  pinResumo = null;
  pinSal = '';
  biometriaAtiva = false;
  await salvarPreferencias();
}

Future<void> definirBiometria(bool ativa) async {
  biometriaAtiva = ativa && bloqueioAtivo;
  await salvarPreferencias();
}

Future<bool> biometriaDisponivel() async {
  try {
    return await canalBloqueio.invokeMethod<bool>('biometriaDisponivel') ?? false;
  } catch (_) {
    return false;
  }
}

/// Mostra a digital/rosto do Android. Cancelar ou falhar devolve false (o PIN continua valendo).
Future<bool> autenticarBiometria() async {
  try {
    return await canalBloqueio.invokeMethod<bool>('autenticar', {'titulo': 'Desbloquear o dPay'}) ?? false;
  } catch (_) {
    return false;
  }
}

/// "Esqueci o PIN" no app oficial: o código de ativação deste aparelho desliga o bloqueio.
/// No app de teste não há código: o caminho é limpar os dados do app no Android.
Future<bool> recuperarComCodigo(String texto) async {
  final pasta = pastaPreferencias;
  if (pasta == null) return false;
  try {
    final dados = jsonDecode(await File(p.join(pasta, 'ativacao.json')).readAsString()) as Map<String, dynamic>;
    if (dados['chave'] != normalizarChave(texto)) return false;
  } catch (_) {
    return false;
  }
  await desativarBloqueio();
  return true;
}
