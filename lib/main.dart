import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'db/clientes_repo.dart';
import 'db/database.dart';
import 'db/recibos_repo.dart';
import 'db/relatorios_repo.dart';
import 'screens/clientes_screen.dart';
import 'screens/empresa_screen.dart';
import 'screens/recibos_screen.dart';
import 'screens/relatorios_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DpayApp(db: await abrirBanco())); // conexão única para o app inteiro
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
  Widget build(BuildContext context) {
    final clientes = ClientesRepo(_db);
    final recibos = RecibosRepo(_db);
    return Scaffold(
      // Sem IndexedStack: trocar de aba recarrega a tela e mostra dados sempre atuais.
      body: switch (_aba) {
        0 => RecibosScreen(
          key: ValueKey(_db), // depois de restaurar, recarrega do banco novo
          recibos: recibos,
          clientes: clientes,
          aoIrParaBackup: () => setState(() {
            _aba = 3; // Empresa: seção Backup e restauração
          }),
        ),
        1 => ClientesScreen(clientes: clientes, recibos: recibos),
        2 => RelatoriosScreen(relatorios: RelatoriosRepo(_db), clientes: clientes),
        _ => EmpresaScreen(
          key: ValueKey(_db), // depois de restaurar, a aba recarrega do banco novo
          db: _db,
          aoTrocarBanco: (db) => setState(() {
            _db = db;
          }),
        ),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _aba,
        onDestinationSelected: (i) => setState(() => _aba = i),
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
