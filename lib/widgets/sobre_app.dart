import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/database.dart';
import '../db/licenca.dart';
import '../screens/manual_screen.dart';
import '../shared/atualizacao.dart';
import '../theme.dart';
import 'pagina.dart';

/// Versão do app, manual e "Buscar atualizações" (o botão do topo do desktop), na aba Ajustes.
class SobreApp extends StatefulWidget {
  const SobreApp({super.key, this.buscar = buscarUltimaRelease, this.abrir = _abrirNoNavegador});
  final Future<Release?> Function() buscar;
  final Future<bool> Function(Uri) abrir;

  @override
  State<SobreApp> createState() => _SobreAppState();
}

Future<bool> _abrirNoNavegador(Uri link) => launchUrl(link, mode: LaunchMode.externalApplication);

class _SobreAppState extends State<SobreApp> {
  bool _verificando = false;
  String? _mensagem;
  bool _erro = false;

  Future<void> _verificar() async {
    setState(() {
      _verificando = true;
      _mensagem = null;
    });
    Release? release;
    String? mensagem;
    var erro = false;
    try {
      release = await widget.buscar();
      final agora = DateTime.now();
      final hora = '${agora.hour.toString().padLeft(2, '0')}:${agora.minute.toString().padLeft(2, '0')}';
      mensagem = release == null || !release.maisNova
          ? 'Você já está na versão mais recente (verificado às $hora).'
          : 'Nova versão v${release.versao} disponível (verificado às $hora).';
    } catch (e) {
      mensagem = mensagemErro(e);
      erro = true;
    }
    if (!mounted) return;
    setState(() {
      _verificando = false;
      _mensagem = mensagem;
      _erro = erro;
    });
    if (release != null && release.maisNova) await _mostrar(release);
  }

  Future<void> _mostrar(Release release) async {
    final baixar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Nova versão v${release.versao}'),
        content: SingleChildScrollView(
          child: Text(
            [
              'Você está na v$versaoApp.',
              if (release.notas.isNotEmpty) release.notas,
              release.temApk
                  ? 'O APK abre no navegador. Depois do download, instale por cima: os dados são mantidos.'
                  : 'Esta versão não tem APK anexado; a página da release será aberta.',
            ].join('\n\n'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Agora não')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(release.temApk ? 'Baixar APK' : 'Abrir release'),
          ),
        ],
      ),
    );
    if (baixar != true || !mounted) return;
    final avisos = ScaffoldMessenger.of(context);
    var abriu = false;
    try {
      abriu = await widget.abrir(release.link);
    } catch (_) {}
    if (!abriu) avisos.showSnackBar(const SnackBar(content: Text('Não foi possível abrir o navegador.')));
  }

  @override
  Widget build(BuildContext context) {
    return Superficie(
      children: [
        const RotuloSecao('Sobre o app'),
        const Text('Versão instalada: dPay-mobile v$versaoApp', style: TextStyle(fontWeight: FontWeight.w600)),
        Text(
          'A internet só é usada na ativação e para consultar a última versão publicada no GitHub: ao abrir '
          'o app, às 10h, 15h e 19h (no Wi-Fi) e em Verificar atualizações agora.',
          style: TextStyle(color: corTextoSecundario),
        ),
        if (licencaAtual.teste)
          Text(
            licencaAtual.expirado
                ? 'Versão de teste: o período terminou.'
                : 'Versão de teste: ${licencaAtual.diasRestantes} dia(s) restante(s).',
            style: TextStyle(color: corPendente, fontWeight: FontWeight.w600),
          ),
        if (_mensagem != null) ...[
          const SizedBox(height: 8),
          Text(
            _mensagem!,
            style: TextStyle(
              color: _erro
                  ? corErro
                  : _mensagem!.startsWith('Nova')
                  ? corPendente
                  : corPago,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ManualScreen())),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('Manual do usuário'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _verificando ? null : _verificar,
          icon: const Icon(Icons.system_update_outlined),
          label: Text(_verificando ? 'Verificando…' : 'Verificar atualizações agora'),
        ),
      ],
    );
  }
}
