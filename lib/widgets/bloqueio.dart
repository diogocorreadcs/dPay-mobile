import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../db/database.dart';
import '../db/licenca.dart';
import '../shared/bloqueio.dart';
import '../shared/preferencias.dart';
import '../theme.dart';
import 'pagina.dart';

/// Tela da abertura com o bloqueio ligado: PIN e, se ativada, a biometria (pedida logo de cara).
class TelaBloqueio extends StatefulWidget {
  const TelaBloqueio({super.key, required this.aoDesbloquear});
  final VoidCallback aoDesbloquear;

  @override
  State<TelaBloqueio> createState() => _TelaBloqueioState();
}

class _TelaBloqueioState extends State<TelaBloqueio> {
  final _pin = TextEditingController();
  String? _erro;
  int _erros = 0;
  DateTime? _esperarAte;
  bool _conferindo = false;

  @override
  void initState() {
    super.initState();
    if (biometriaAtiva) WidgetsBinding.instance.addPostFrameCallback((_) => _biometria());
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _biometria() async {
    if (await autenticarBiometria() && mounted) widget.aoDesbloquear();
  }

  Future<void> _entrar() async {
    final espera = _esperarAte;
    if (espera != null && DateTime.now().isBefore(espera)) {
      setState(() {
        _erro = 'Muitas tentativas. Aguarde ${espera.difference(DateTime.now()).inSeconds + 1} s.';
      });
      return;
    }
    setState(() {
      _conferindo = true;
    });
    final ok = await conferirPin(_pin.text);
    if (!mounted) return;
    if (ok) return widget.aoDesbloquear();
    _erros++;
    setState(() {
      _conferindo = false;
      _pin.clear();
      if (_erros >= tentativasPin) {
        _erros = 0;
        _esperarAte = DateTime.now().add(esperaBloqueio);
        _erro = 'Muitas tentativas. Aguarde ${esperaBloqueio.inSeconds} s.';
      } else {
        _erro = 'PIN incorreto.';
      }
    });
  }

  Future<void> _esqueci() async {
    if (licencaAtual.teste) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Esqueci o PIN'),
          content: const Text(
            'Na versão de teste não há código de ativação para desligar o bloqueio. Para voltar a usar, '
            'limpe os dados do dPay nas configurações do Android (os dados do teste serão apagados).',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Entendi'))],
        ),
      );
      return;
    }
    final desbloqueou = await showDialog<bool>(context: context, builder: (_) => const _DialogoRecuperar());
    if (desbloqueou == true && mounted) widget.aoDesbloquear();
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
                Icon(Icons.lock_outline, size: 40, color: corPrimaria),
                const SizedBox(height: 12),
                Text(
                  'Digite o PIN para abrir o dPay',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: corTexto, fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _pin,
                  autofocus: !biometriaAtiva,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(fontSize: 24, letterSpacing: 8),
                  decoration: const InputDecoration(hintText: 'PIN'),
                  onChanged: (_) => setState(() {
                    _erro = null;
                  }),
                  onSubmitted: (_) => _entrar(),
                ),
                if (_erro != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _erro!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: corErro),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _conferindo || _pin.text.length < 4 ? null : _entrar,
                  child: const Text('Entrar'),
                ),
                if (biometriaAtiva) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _biometria,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Usar digital ou rosto'),
                  ),
                ],
                TextButton(onPressed: _esqueci, child: const Text('Esqueci o PIN')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogoRecuperar extends StatefulWidget {
  const _DialogoRecuperar();

  @override
  State<_DialogoRecuperar> createState() => _DialogoRecuperarState();
}

class _DialogoRecuperarState extends State<_DialogoRecuperar> {
  final _codigo = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    if (await recuperarComCodigo(_codigo.text)) {
      if (mounted) Navigator.pop(context, true);
      return;
    }
    setState(() {
      _erro = 'O código não confere com a ativação deste aparelho.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Esqueci o PIN'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Digite o código de ativação deste aparelho (o mesmo enviado pelo administrador). '
            'O bloqueio será desligado e você pode criar um PIN novo em Ajustes.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codigo,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(hintText: 'XXXX-XXXX-XXXX-XXXX'),
          ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: corErro)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: _confirmar, child: const Text('Desbloquear')),
      ],
    );
  }
}

/// Seção de Ajustes: ligar o PIN, trocar, desligar e usar a biometria.
class BloqueioAjustes extends StatefulWidget {
  const BloqueioAjustes({super.key});

  @override
  State<BloqueioAjustes> createState() => _BloqueioAjustesState();
}

class _BloqueioAjustesState extends State<BloqueioAjustes> {
  late final Future<bool> _temBiometria = biometriaDisponivel();

  Future<void> _novoPin() async {
    final avisos = ScaffoldMessenger.of(context);
    final pin = await showDialog<String>(context: context, builder: (_) => const _DialogoNovoPin());
    if (pin == null) return;
    try {
      await definirPin(pin);
      avisos.showSnackBar(const SnackBar(content: Text('PIN salvo. Ele será pedido ao abrir o app.')));
    } catch (e) {
      avisos.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
    }
    if (mounted) setState(() {});
  }

  Future<void> _desligar() async {
    await desativarBloqueio();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Superficie(
      children: [
        const RotuloSecao('Bloqueio do app'),
        Text(
          'Opcional: pede um PIN (ou digital/rosto) sempre que o app é aberto. Não muda a ativação nem os dados.',
          style: TextStyle(color: corTextoSecundario),
        ),
        Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pedir PIN ao abrir'),
                value: bloqueioAtivo,
                onChanged: (ligar) => ligar ? _novoPin() : _desligar(),
              ),
              if (bloqueioAtivo) ...[
                FutureBuilder<bool>(
                  future: _temBiometria,
                  builder: (context, snap) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Usar digital ou rosto'),
                    subtitle: snap.data == false
                        ? const Text(
                            'Indisponível: cadastre uma digital ou o rosto no Android (Android 10 ou mais novo).',
                          )
                        : null,
                    value: biometriaAtiva && snap.data == true,
                    onChanged: snap.data == true
                        ? (v) async {
                            await definirBiometria(v);
                            if (mounted) setState(() {});
                          }
                        : null,
                  ),
                ),
                OutlinedButton(onPressed: _novoPin, child: const Text('Trocar PIN')),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _DialogoNovoPin extends StatefulWidget {
  const _DialogoNovoPin();

  @override
  State<_DialogoNovoPin> createState() => _DialogoNovoPinState();
}

class _DialogoNovoPinState extends State<_DialogoNovoPin> {
  final _pin = TextEditingController();
  final _repetir = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _pin.dispose();
    _repetir.dispose();
    super.dispose();
  }

  void _confirmar() {
    if (!RegExp(r'^\d{4,6}$').hasMatch(_pin.text)) {
      setState(() {
        _erro = 'O PIN precisa ter de 4 a 6 números.';
      });
    } else if (_pin.text != _repetir.text) {
      setState(() {
        _erro = 'Os dois PINs não são iguais.';
      });
    } else {
      Navigator.pop(context, _pin.text);
    }
  }

  TextField _campo(TextEditingController c, String rotulo) => TextField(
    controller: c,
    obscureText: true,
    keyboardType: TextInputType.number,
    maxLength: 6,
    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: rotulo),
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Criar PIN'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _campo(_pin, 'PIN (4 a 6 números)'),
          const SizedBox(height: 12),
          _campo(_repetir, 'Repita o PIN'),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: corErro)),
            ),
          const SizedBox(height: 8),
          Text(
            licencaAtual.teste
                ? 'Se esquecer, na versão de teste será preciso limpar os dados do app.'
                : 'Se esquecer, o código de ativação deste aparelho desliga o bloqueio.',
            style: TextStyle(color: corTextoSecundario, fontSize: 12),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _confirmar, child: const Text('Salvar PIN')),
      ],
    );
  }
}
