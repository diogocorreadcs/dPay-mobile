import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'db/clientes_repo.dart';
import 'db/database.dart';
import 'db/licenca.dart';
import 'db/recibos_repo.dart';
import 'db/relatorios_repo.dart';
import 'screens/clientes_screen.dart';
import 'screens/empresa_screen.dart';
import 'screens/recibos_screen.dart';
import 'screens/relatorios_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await abrirBanco(); // conexão única para o app inteiro
  await carregarLicenca(db);
  runApp(DpayApp(db: db));
}

class DpayApp extends StatelessWidget {
  const DpayApp({super.key, required this.db});
  final Database db;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dPay',
      debugShowCheckedModeBanner: false,
      theme: dpayTema,
      home: _Inicio(db: db),
    );
  }
}

class _Inicio extends StatefulWidget {
  const _Inicio({required this.db});
  final Database db;

  @override
  State<_Inicio> createState() => _InicioState();
}

class _InicioState extends State<_Inicio> {
  int _aba = 0;
  // A restauração de backup troca a conexão; os repositórios são recriados a partir dela.
  late Database _db = widget.db;

  @override
  void initState() {
    super.initState();
    if (licencaAtual.migracaoPendente) WidgetsBinding.instance.addPostFrameCallback((_) => _perguntarMigracao());
  }

  /// Versão oficial aberta sobre os dados da versão de teste (instalada por cima).
  Future<void> _perguntarMigracao() async {
    while (mounted) {
      final recomecar = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Bem-vindo à versão oficial'),
          content: const Text(
            'Notei que você usou a versão de teste do nosso app, gostaria de manter os dados de lá ou '
            'recomeçar do zero nesta versão oficial?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Recomeçar do zero')),
            FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Manter os dados')),
          ],
        ),
      );
      if (!mounted) return;
      if (recomecar == true) {
        final confirmar = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Recomeçar do zero'),
            content: const Text(
              'Clientes, recibos, pagamentos, assinaturas e o perfil da empresa da versão de teste serão apagados. '
              'Deseja continuar?',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Voltar')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apagar e recomeçar')),
            ],
          ),
        );
        if (confirmar != true) continue;
      }
      try {
        recomecar == true ? await recomecarDoZero(_db) : await manterDadosDoTeste(_db);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensagemErro(e))));
        continue;
      }
      if (!mounted) return;
      setState(() {
        _aba = 0; // recarrega a aba com os dados mantidos ou zerados
        _versao++;
      });
      return;
    }
  }

  int _versao = 0; // muda a chave das telas para recarregarem depois de recomeçar do zero

  @override
  Widget build(BuildContext context) {
    final clientes = ClientesRepo(_db);
    final recibos = RecibosRepo(_db);
    // Sem IndexedStack: trocar de aba recarrega a tela e mostra dados sempre atuais. A chave recarrega
    // a aba depois de restaurar um backup ou recomeçar do zero.
    final aba = KeyedSubtree(
      key: ValueKey((_db, _versao)),
      child: switch (_aba) {
        0 => RecibosScreen(
          recibos: recibos,
          clientes: clientes,
          aoIrParaBackup: () => setState(() {
            _aba = 3; // Empresa: seção Backup e restauração
          }),
        ),
        1 => ClientesScreen(clientes: clientes, recibos: recibos),
        2 => RelatoriosScreen(relatorios: RelatoriosRepo(_db), clientes: clientes),
        _ => EmpresaScreen(
          db: _db,
          aoTrocarBanco: (db) async {
            await carregarLicenca(db); // o prazo do teste veio mesclado com o do backup
            if (!mounted) return;
            setState(() {
              _db = db;
            });
          },
        ),
      },
    );
    return Scaffold(
      // Com o teclado aberto o aviso sai, para não apertar o cabeçalho das abas.
      body: licencaAtual.expirado && MediaQuery.viewInsetsOf(context).bottom == 0
          ? Column(
              children: [
                const AvisoTesteEncerrado(),
                Expanded(
                  child: MediaQuery.removePadding(context: context, removeTop: true, child: aba),
                ),
              ],
            )
          : aba,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _aba,
        onDestinationSelected: (i) => setState(() {
          _aba = i;
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Recibos',
          ),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Clientes'),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Relatórios',
          ),
          NavigationDestination(
            icon: Icon(Icons.business_outlined),
            selectedIcon: Icon(Icons.business),
            label: 'Empresa',
          ),
        ],
      ),
    );
  }
}

/// Faixa no topo de todas as abas quando o período de teste terminou.
class AvisoTesteEncerrado extends StatelessWidget {
  const AvisoTesteEncerrado({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: corPendenteFundo,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              const Icon(Icons.lock_clock_outlined, color: corPendente),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  mensagemTesteEncerrado,
                  style: const TextStyle(color: corPendente, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
