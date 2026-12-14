import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../db/database.dart';
import '../shared/ativacao.dart';
import '../shared/suporte.dart';
import '../theme.dart';

/// Tela única do app oficial ainda não ativado: o código e a ajuda. Nada do app aparece antes da ativação.
class AtivacaoScreen extends StatefulWidget {
  const AtivacaoScreen({super.key, required this.pasta, required this.aoAtivar});
  final String pasta; // onde fica ativacao.json (a pasta do banco)
  final VoidCallback aoAtivar;

  @override
  State<AtivacaoScreen> createState() => _AtivacaoScreenState();
}

class _AtivacaoScreenState extends State<AtivacaoScreen> {
  final _codigo = TextEditingController();
  bool _ativando = false;
  String? _erro;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _ativar() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _ativando = true;
      _erro = null;
    });
    try {
      await ativar(_codigo.text, widget.pasta);
      if (mounted) widget.aoAtivar();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ativando = false;
        _erro = mensagemErro(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Insira o código do aplicativo:',
                        style: TextStyle(color: corTexto, fontSize: 20, fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Ajuda',
                      onPressed: () => mostrarAjudaAtivacao(context),
                      icon: Icon(Icons.help_outline, color: corPrimaria),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _codigo,
                  enabled: !_ativando,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(fontSize: 20, letterSpacing: 1.5, fontFeatures: numerosTabulares),
                  decoration: const InputDecoration(hintText: 'XXXX-XXXX-XXXX-XXXX'),
                  inputFormatters: [_MascaraChave()],
                  onChanged: (_) => setState(() {
                    _erro = null;
                  }),
                  onSubmitted: (_) => _ativar(),
                ),
                if (_erro != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_erro!, style: TextStyle(color: corErro)),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _ativando || normalizarChave(_codigo.text).length != 16 ? null : _ativar,
                  child: Text(_ativando ? 'Ativando…' : 'Ativar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Explica de onde vem o código e as regras da ativação.
Future<void> mostrarAjudaAtivacao(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Onde consigo o código?'),
    content: const Text(
      'Ao realizar a compra do dPay, o administrador envia para você um código de 16 letras e números, '
      'no formato XXXX-XXXX-XXXX-XXXX.\n\n'
      'Digite o código aqui com o celular conectado a uma rede Wi-Fi. Depois de ativado, o app funciona '
      'sem internet.\n\n'
      'Cada código ativa um único celular. Se trocar de aparelho, fale com o administrador para liberar o '
      'código.',
    ),
    actions: [
      TextButton(onPressed: () => contatarSuporte(context), child: const Text('Falar com o suporte')),
      FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Entendi')),
    ],
  ),
);

/// Maiúsculas, só o alfabeto da chave e hífen a cada 4 caracteres.
class _MascaraChave extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final texto = exibirChave(newValue.text);
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
  }
}
