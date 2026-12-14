import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre o link em outro app (WhatsApp, navegador). Trocável nos testes.
@visibleForTesting
Future<bool> Function(Uri link) abrirExterno = (link) => launchUrl(link, mode: LaunchMode.externalApplication);

/// Abre [link] fora do app; se nada abrir, avisa em vez de falhar em silêncio.
Future<void> abrirLink(BuildContext context, Uri link) async {
  final avisos = ScaffoldMessenger.of(context);
  var abriu = false;
  try {
    abriu = await abrirExterno(link);
  } catch (_) {}
  if (!abriu) avisos.showSnackBar(const SnackBar(content: Text('Não foi possível abrir o link.')));
}

/// Tenta abrir [link] fora do app, sem aviso: false quando nada abriu.
Future<bool> tentarAbrir(Uri link) async {
  try {
    return await abrirExterno(link);
  } catch (_) {
    return false;
  }
}
