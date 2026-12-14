import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../theme.dart';
import 'cobranca.dart';

// Preferências ficam num JSON ao lado do banco, como o backup-metadata.json: restaurar um backup não as troca.
File? _arquivo;

/// Modelo da mensagem de cobrança no WhatsApp (variáveis em lib/shared/cobranca.dart).
String modeloCobranca = modeloCobrancaPadrao;

/// Lê o tema e o modelo de cobrança gravados em [pasta] (a pasta do banco). Arquivo ausente ou
/// inválido mantém os padrões: preferência nunca impede o app de abrir.
Future<void> carregarPreferencias(String pasta) async {
  _arquivo = File(p.join(pasta, 'preferencias.json'));
  try {
    if (!await _arquivo!.exists()) return;
    final dados = jsonDecode(await _arquivo!.readAsString()) as Map<String, dynamic>;
    temaEscuro = dados['temaEscuro'] == true;
    final modelo = dados['modeloCobranca'];
    if (modelo is String && modelo.trim().isNotEmpty) modeloCobranca = modelo;
  } catch (_) {}
}

Future<void> _salvar() async {
  final arquivo = _arquivo;
  if (arquivo == null) return; // testes sem pasta
  final temporario = File('${arquivo.path}.tmp');
  await temporario.writeAsString(jsonEncode({'temaEscuro': temaEscuro, 'modeloCobranca': modeloCobranca}));
  await temporario.rename(arquivo.path);
}

/// Troca o tema e reconstrói todas as telas abertas, inclusive diálogos e páginas empilhadas:
/// as cores de lib/theme.dart são lidas de novo no build.
Future<void> trocarTema(bool escuro) async {
  temaEscuro = escuro;
  void reconstruir(Element e) {
    e.markNeedsBuild();
    e.visitChildren(reconstruir);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(reconstruir);
  await _salvar();
}

Future<void> salvarModeloCobranca(String modelo) async {
  modeloCobranca = modelo.trim().isEmpty ? modeloCobrancaPadrao : modelo;
  await _salvar();
}
