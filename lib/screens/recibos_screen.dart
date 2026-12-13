import 'package:material_ui/material_ui.dart';

import '../db/clientes_repo.dart';
import '../db/database.dart';
import '../db/recibos_repo.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import '../theme.dart';
import '../widgets/pagina.dart';
import 'recibo_editor_screen.dart';
import 'recibo_visualizacao_screen.dart';

class RecibosScreen extends StatefulWidget {
  const RecibosScreen({super.key, required this.recibos, required this.clientes});
  final RecibosRepo recibos;
  final ClientesRepo clientes;

  @override
  State<RecibosScreen> createState() => _RecibosScreenState();
}

class _RecibosScreenState extends State<RecibosScreen> {
  late Future<List<Recibo>> _lista = widget.recibos.listar();
  final _busca = TextEditingController();
  String _situacao = 'todos'; // 'todos' | 'pendente' | 'quitado'
  int? _ano; // ano da parcela; null = todos
  String _notaFiscal = 'todas'; // 'todas' | 'com' | 'sem'

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  // Bloco com chaves: um callback de seta devolveria a Future e o setState a rejeita no modo debug.
  void _recarregar() => setState(() {
    _lista = widget.recibos.listar();
  });

  Future<void> _novo() async {
    if (await abrirEditorRecibo(context, recibos: widget.recibos, clientes: widget.clientes)) _recarregar();
  }

  Future<void> _editar(Recibo r) async {
    final salvo = await abrirEditorRecibo(context, recibos: widget.recibos, clientes: widget.clientes, reciboId: r.id);
    if (salvo && mounted) _recarregar();
  }

  Future<void> _visualizar(Recibo r) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReciboVisualizacaoScreen(recibos: widget.recibos, clientes: widget.clientes, reciboId: r.id),
      ),
    );
    if (mounted) _recarregar(); // pode ter editado ou repetido lá dentro
  }

  /// Mesmos filtros do ReceiptsPage do desktop, aplicados na lista já carregada.
  List<Recibo> _filtrar(List<Recibo> todos) {
    final termo = _busca.text.trim().toLowerCase();
    return [
      for (final r in todos)
        if ((termo.isEmpty ||
                r.clienteNome.toLowerCase().contains(termo) ||
                r.descricao.toLowerCase().contains(termo)) &&
            (_situacao == 'todos' || r.quitado == (_situacao == 'quitado')) &&
            (_ano == null || r.parcelaAno == _ano) &&
            (_notaFiscal == 'todas' || r.notaFiscal == (_notaFiscal == 'com')))
          r,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _novo,
        tooltip: 'Novo recibo',
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        bottom: false,
        child: FutureBuilder<List<Recibo>>(
          future: _lista,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text(mensagemErro(snap.error!), textAlign: TextAlign.center));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final todos = snap.data!;
            final filtrados = _filtrar(todos);
            // Tudo num só ListView: o topo (busca e filtros) rola junto com a lista em telas pequenas.
            return ListView.builder(
              padding: const EdgeInsets.only(bottom: 88), // espaço para o botão +
              itemCount: filtrados.length + 1,
              itemBuilder: (context, i) => i == 0
                  ? _topo(todos, filtrados.isEmpty)
                  : ItemRecibo(
                      recibo: filtrados[i - 1],
                      onVisualizar: () => _visualizar(filtrados[i - 1]),
                      onEditar: () => _editar(filtrados[i - 1]),
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _topo(List<Recibo> todos, bool vazio) {
    final anos = {for (final r in todos) ?r.parcelaAno}.toList()..sort((a, b) => b - a);
    if (_ano != null && !anos.contains(_ano)) _ano = null; // o ano filtrado pode ter sumido após uma edição
    final pendentes = todos.where((r) => !r.quitado).length;
    final emAberto = todos.fold(0, (soma, r) => soma + r.saldo);
    final bloqueados = todos.where((r) => r.bloqueado).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Cabecalho(
          secao: 'DOCUMENTOS',
          titulo: 'Recibos',
          descricao: 'Consulte e edite os recibos dos seus clientes.',
        ),
        Indicadores([
          ('No arquivo', '${todos.length}', null),
          ('Com saldo', '$pendentes', pendentes > 0 ? corPendente : null),
          ('Em aberto', formatCurrency(emAberto), emAberto > 0 ? corPendente : null),
          ('Bloqueados por assinatura', '$bloqueados', null),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _busca,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Buscar recibos',
              hintText: 'Buscar por cliente ou descrição',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'todos', label: Text('Todos')),
              ButtonSegment(value: 'pendente', label: Text('Pendentes')),
              ButtonSegment(value: 'quitado', label: Text('Quitados')),
            ],
            selected: {_situacao},
            onSelectionChanged: (s) => setState(() {
              _situacao = s.first;
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int?>(
                  key: ValueKey(anos.join(',')), // recria quando a lista de anos muda
                  initialValue: _ano,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Ano da parcela'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Todos os anos')),
                    for (final a in anos) DropdownMenuItem(value: a, child: Text('$a')),
                  ],
                  onChanged: (v) => setState(() {
                    _ano = v;
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _notaFiscal,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Nota fiscal'),
                  items: const [
                    DropdownMenuItem(value: 'todas', child: Text('Todas')),
                    DropdownMenuItem(value: 'com', child: Text('Com NF')),
                    DropdownMenuItem(value: 'sem', child: Text('Sem NF')),
                  ],
                  onChanged: (v) => setState(() {
                    _notaFiscal = v!;
                  }),
                ),
              ),
            ],
          ),
        ),
        const Divider(),
        if (vazio)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  todos.isEmpty ? 'Nenhum recibo emitido' : 'Nenhum recibo corresponde aos filtros',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  todos.isEmpty
                      ? 'Crie um recibo para começar seu histórico.'
                      : 'Altere a busca ou os filtros selecionados.',
                  style: const TextStyle(color: corTextoSecundario),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class ItemRecibo extends StatelessWidget {
  const ItemRecibo({super.key, required this.recibo, required this.onVisualizar, required this.onEditar});
  final Recibo recibo;
  final VoidCallback onVisualizar;
  final VoidCallback onEditar;

  @override
  Widget build(BuildContext context) {
    final r = recibo;
    const pequeno = TextStyle(color: corTextoSecundario, fontSize: 12);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: corBorda)),
      ),
      child: InkWell(
        onTap: onVisualizar,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    r.codigo,
                    style: const TextStyle(
                      color: corTextoSecundario,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .9,
                      fontFeatures: numerosTabulares,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    r.quitado ? 'Quitado' : 'Saldo pendente',
                    style: TextStyle(
                      color: r.quitado ? corPago : corPendente,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(r.clienteNome, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              Text(r.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  style: pequeno,
                  children: [
                    if (r.parcela != null) TextSpan(text: 'Parcela: ${r.parcela} · '),
                    TextSpan(
                      text: r.notaFiscal ? 'Nota fiscal emitida' : 'Sem nota fiscal',
                      style: r.notaFiscal ? const TextStyle(color: corPago) : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(
                  style: const TextStyle(fontFeatures: numerosTabulares),
                  children: [
                    TextSpan(text: 'Total ${formatCurrency(r.valorTotal)}  ·  Pago ${formatCurrency(r.valorPago)}'),
                    if (!r.quitado)
                      TextSpan(
                        text: '  ·  Falta ${formatCurrency(r.saldo)}',
                        style: const TextStyle(color: corPendente, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  style: pequeno,
                  children: [
                    TextSpan(
                      text: 'Empresa: ${r.empresaAssinou ? 'assinou' : 'pendente'}',
                      style: r.empresaAssinou ? const TextStyle(color: corPago) : null,
                    ),
                    const TextSpan(text: ' · '),
                    TextSpan(
                      text: 'Cliente: ${r.clienteAssinou ? 'assinou' : 'pendente'}',
                      style: r.clienteAssinou ? const TextStyle(color: corPago) : null,
                    ),
                  ],
                ),
              ),
              if (r.bloqueado)
                const Text(
                  'Bloqueado por assinatura. Abra o recibo e desmarque todas as assinaturas para editar.',
                  style: pequeno,
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(dataBr(dataIso(DateTime.parse(r.criadoEm).toLocal())), style: pequeno),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: r.bloqueado ? null : onEditar,
                    style: botaoCompacto,
                    child: const Text('Editar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: onVisualizar, style: botaoCompacto, child: const Text('Visualizar')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
