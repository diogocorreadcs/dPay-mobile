import 'package:material_ui/material_ui.dart';

import 'db/clientes_repo.dart';
import 'db/database.dart';
import 'db/recibos_repo.dart';
import 'screens/clientes_screen.dart';
import 'screens/recibos_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await abrirBanco(); // conexão única para o app inteiro
  runApp(DpayApp(clientes: ClientesRepo(db), recibos: RecibosRepo(db)));
}

class DpayApp extends StatelessWidget {
  const DpayApp({super.key, required this.clientes, required this.recibos});
  final ClientesRepo clientes;
  final RecibosRepo recibos;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dPay',
      debugShowCheckedModeBanner: false,
      theme: dpayTema,
      home: _Inicio(clientes: clientes, recibos: recibos),
    );
  }
}

class _Inicio extends StatefulWidget {
  const _Inicio({required this.clientes, required this.recibos});
  final ClientesRepo clientes;
  final RecibosRepo recibos;

  @override
  State<_Inicio> createState() => _InicioState();
}

class _InicioState extends State<_Inicio> {
  int _aba = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Sem IndexedStack: trocar de aba recarrega a tela e mostra dados sempre atuais.
      body: _aba == 0
          ? RecibosScreen(recibos: widget.recibos, clientes: widget.clientes)
          : ClientesScreen(clientes: widget.clientes, recibos: widget.recibos),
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
        ],
      ),
    );
  }
}
