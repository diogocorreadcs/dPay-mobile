import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'db/clientes_repo.dart';
import 'db/database.dart';
import 'db/licenca.dart';
import 'db/recibos_repo.dart';
import 'db/relatorios_repo.dart';
import 'screens/ativacao_screen.dart';
import 'screens/clientes_screen.dart';
import 'screens/configuracoes_screen.dart';
import 'screens/empresa_screen.dart';
import 'screens/recibos_screen.dart';
import 'screens/relatorios_screen.dart';
import 'shared/ativacao.dart';
import 'shared/atualizacao.dart';
import 'shared/bloqueio.dart';
import 'shared/preferencias.dart';
import 'theme.dart';
import 'widgets/bloqueio.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await abrirBanco(); // conexão única para o app inteiro
  await carregarLicenca(db);
  final pasta = p.dirname(db.path);
  await carregarPreferencias(pasta); // tema e mensagem de cobrança
  // O app oficial só abre depois de ativado por código; o de teste é livre (veja docs/ATIVACAO.md).
  final ativado = modoTeste || await ativacaoValida(pasta);
  runApp(DpayApp(db: db, ativado: ativado));
}

class DpayApp extends StatelessWidget {
  const DpayApp({super.key, required this.db, this.ativado = true});
  final Database db;
  final bool ativado;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dPay',
      debugShowCheckedModeBanner: false,
      theme: dpayTema, // lido de novo a cada troca de tema (trocarTema reconstrói tudo)
      builder: (context, filho) => AnnotatedRegion<SystemUiOverlayStyle>(value: estiloBarraSistema, child: filho!),
      home: _Portao(db: db, ativado: ativado),
    );
  }
}

/// Antes do app: a tela do código (app oficial sem ativação) e depois o PIN (bloqueio ligado em Ajustes).
class _Portao extends StatefulWidget {
  const _Portao({required this.db, required this.ativado});
  final Database db;
  final bool ativado;

  @override
  State<_Portao> createState() => _PortaoState();
}

class _PortaoState extends State<_Portao> {
  late bool _ativado = widget.ativado;
  bool _desbloqueado = !bloqueioAtivo;

  @override
  Widget build(BuildContext context) {
    if (!_ativado) {
      return AtivacaoScreen(
        pasta: p.dirname(widget.db.path),
        aoAtivar: () => setState(() {
          _ativado = true;
        }),
      );
    }
    if (!_desbloqueado) {
      return TelaBloqueio(
        aoDesbloquear: () => setState(() {
          _desbloqueado = true;
        }),
      );
    }
    return _Inicio(db: widget.db);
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
  static const _abaConfiguracoes = 4;
  DateTime? _ultimaConsulta; // ao voltar para o app, consulta de novo só depois de 1 hora
  late final _ciclo = AppLifecycleListener(onResume: _avisarAtualizacao);
  // A restauração de backup troca a conexão; os repositórios são recriados a partir dela.
  late Database _db = widget.db;

  @override
  void initState() {
    super.initState();
    _ciclo; // começa a ouvir a volta ao app
    WidgetsBinding.instance.addPostFrameCallback((_) => _avisarAtualizacao());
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

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  /// Ao abrir o app (e ao voltar a ele), um aviso pequeno só quando há versão nova. Sem internet ou
  /// com erro, nada aparece: o app continua offline.
  Future<void> _avisarAtualizacao() async {
    final agora = DateTime.now();
    if (_ultimaConsulta != null && agora.difference(_ultimaConsulta!) < const Duration(hours: 1)) return;
    _ultimaConsulta = agora;
    Release? release;
    try {
      release = await buscarUltimaRelease();
    } catch (_) {
      return;
    }
    if (release == null || !release.maisNova || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Atualização disponível'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Ver',
          onPressed: () => setState(() {
            _aba = _abaConfiguracoes; // "Verificar atualizações agora" fica no fim de Configurações
          }),
        ),
      ),
    );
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
            _aba = _abaConfiguracoes; // seção Backup e restauração
          }),
        ),
        1 => ClientesScreen(clientes: clientes, recibos: recibos),
        2 => RelatoriosScreen(relatorios: RelatoriosRepo(_db), clientes: clientes),
        3 => EmpresaScreen(db: _db),
        _ => ConfiguracoesScreen(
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
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Ajustes', // "Configurações" não cabe em 5 abas; a tela tem esse título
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
              Icon(Icons.lock_clock_outlined, color: corPendente),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  mensagemTesteEncerrado,
                  style: TextStyle(color: corPendente, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
