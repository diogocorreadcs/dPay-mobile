import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/links.dart';
import 'atualizacao.dart';

/// WhatsApp do suporte, só com dígitos e DDI (ex.: 55DDNNNNNNNNN). Vem do `.env` (fora do Git) no build:
/// `flutter build apk --dart-define-from-file=.env`. Vazio num build sem o arquivo.
const numeroSuporte = String.fromEnvironment('DPAY_SUPORTE');

String get _mensagem => 'Olá! Preciso de ajuda com o dPay-mobile v$versaoApp.';

/// "+55 (69) 99999-9999" para mostrar e copiar.
String numeroSuporteFormatado(String numero) {
  final d = numero.replaceAll(RegExp(r'\D'), '');
  if (d.length != 13 || !d.startsWith('55')) return '+$d';
  return '+55 (${d.substring(2, 4)}) ${d.substring(4, 9)}-${d.substring(9)}';
}

/// Abre o WhatsApp do suporte com a mensagem pronta. Sem o WhatsApp instalado, oferece o navegador
/// (wa.me) e copiar o número.
Future<void> contatarSuporte(BuildContext context, {String numero = numeroSuporte}) async {
  final avisos = ScaffoldMessenger.of(context);
  final digitos = numero.replaceAll(RegExp(r'\D'), '');
  if (digitos.isEmpty) {
    avisos.showSnackBar(const SnackBar(content: Text('O contato do suporte não está configurado nesta versão.')));
    return;
  }
  final texto = Uri.encodeComponent(_mensagem);
  final abriu = await tentarAbrir(Uri.parse('whatsapp://send?phone=$digitos&text=$texto'));
  if (abriu || !context.mounted) return;
  final formatado = numeroSuporteFormatado(digitos);
  final escolha = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('WhatsApp não abriu'),
      content: Text(
        'Não encontramos o WhatsApp neste celular. Você pode abrir a conversa no navegador '
        'ou copiar o número do suporte: $formatado',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, 'copiar'), child: const Text('Copiar número')),
        FilledButton(onPressed: () => Navigator.pop(context, 'navegador'), child: const Text('Abrir no navegador')),
      ],
    ),
  );
  if (escolha == 'copiar') {
    await Clipboard.setData(ClipboardData(text: formatado));
    avisos.showSnackBar(const SnackBar(content: Text('Número do suporte copiado.')));
  } else if (escolha == 'navegador' && context.mounted) {
    await abrirLink(context, Uri.parse('https://wa.me/$digitos?text=$texto'));
  }
}
