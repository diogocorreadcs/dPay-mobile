import 'package:material_ui/material_ui.dart';

import '../db/clientes_repo.dart';
import '../db/backup.dart';
import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../db/recibos_repo.dart';
import '../models/recibo.dart';
import '../models/relatorio.dart';
import '../shared/cobranca.dart';
import '../shared/money.dart';
import '../shared/preferencias.dart';
import '../shared/transport_description.dart';
import '../shared/whatsapp.dart';
import '../theme.dart';
import '../widgets/links.dart';
import '../widgets/pagamento_rapido.dart';
import '../widgets/pagina.dart';
import 'recibo_editor_screen.dart';
import 'recibo_visualizacao_screen.dart';

class RecibosScreen extends StatefulWidget {
  const RecibosScreen({super.key, required this.recibos, required this.clientes, this.aoIrParaBackup});
  final RecibosRepo recibos;
  final ClientesRepo clientes;
  final VoidCallback? aoIrParaBackup; // o aviso de backup leva à aba Configurações

  @override
  State<RecibosScreen> createState() => _RecibosScreenState();
}

class _RecibosScreenState extends State<RecibosScreen> {
  late Future<(List<Recibo>, int)> _lista = _carregar();
  final _busca = TextEditingController();
  late final Future<DateTime?> _ultimoBackup = ultimoBackup(widget.recibos.db);
  String _situacao = 'todos'; // 'todos' | 'pendente' (Em aberto) | 'parcial' | 'atrasado' | 'quitado' (Pagos)
  int? _clienteId; // null = todos
  String? _aluno; // chaveAluno; null = todos
  int? _ano; // ano da parcela; null = todos
  String _notaFiscal = 'todas'; // 'todas' | 'com' | 'sem'

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  /// Recibos e o que entrou no caixa no mês: recarregados juntos a cada criação, pagamento ou edição.
  Future<(List<Recibo>, int)> _carregar() async =>
      (await widget.recibos.listar(), await widget.recibos.recebidoNoMes(DateTime.now()));

  // Bloco com chaves: um callback de seta devolveria a Future e o setState a rejeita no modo debug.
  void _recarregar() => setState(() {
    _lista = _carregar();
  });

  Future<void> _gerarRecorrentes() async {
    final avisos = ScaffoldMessenger.of(context);
    try {
      final criados = await widget.recibos.gerarRecorrentes(DateTime.now());
      avisos.showSnackBar(SnackBar(content: Text('$criados recibo(s) do mês criado(s).')));
    } catch (e) {
      avisos.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
    }
    if (mounted) _recarregar();
  }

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

  Future<void> _receber(Recibo r) async {
    if (await receberPagamento(context, widget.recibos, r) && mounted) _recarregar();
  }

  Future<void> _cobrar(Recibo r) async {
    final empresa = await EmpresaRepo(widget.recibos.db).obter();
    final nome = empresa.nomeFantasia.isNotEmpty ? empresa.nomeFantasia : empresa.razaoSocial;
    final link = linkWhatsApp(r.clienteTelefone, mensagemCobranca(modeloCobranca, r, nome, pix: empresa.pix));
    if (!mounted) return;
    if (link == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Cadastre o telefone do cliente com DDD para cobrar no WhatsApp.')));
      return;
    }
    await abrirLink(context, link);
  }

  // Texto de busca de cada recibo, normalizado uma vez por carga da lista (e não a cada letra digitada).
  List<Recibo>? _indexados;
  List<String> _chaves = const [];

  /// Mesmos filtros do ReceiptsPage do desktop, aplicados na lista já carregada. A busca procura no
  /// cliente, aluno, descrição, número do recibo e CPF; os filtros se combinam entre si.
  List<Recibo> _filtrar(List<Recibo> todos) {
    if (!identical(_indexados, todos)) {
      _indexados = todos;
      _chaves = [
        for (final r in todos)
          normalizarNome([r.clienteNome, r.parcelaNomeAluno ?? '', r.descricao, r.codigo, r.clienteCpf].join('\n')),
      ];
    }
    final termo = normalizarNome(_busca.text.trim());
    return [
      for (var i = 0; i < todos.length; i++)
        if (_passa(todos[i], termo.isEmpty || _chaves[i].contains(termo))) todos[i],
    ];
  }

  bool _passa(Recibo r, bool achou) =>
      achou &&
      (_clienteId == null || r.clienteId == _clienteId) &&
      (_aluno == null || chaveAluno(r.clienteId, r.parcelaNomeAluno ?? '') == _aluno) &&
      switch (_situacao) {
        'pendente' => !r.quitado,
        'parcial' => r.parcial,
        'atrasado' => r.atrasado(_hoje),
        'quitado' => r.quitado,
        _ => true,
      } &&
      (_ano == null || r.parcelaAno == _ano) &&
      (_notaFiscal == 'todas' || r.notaFiscal == (_notaFiscal == 'com'));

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
        child: FutureBuilder<(List<Recibo>, int)>(
          future: _lista,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text(mensagemErro(snap.error!), textAlign: TextAlign.center));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final (todos, recebidoMes) = snap.data!;
            final filtrados = _filtrar(todos);
            // Tudo num só ListView: o topo (busca e filtros) rola junto com a lista em telas pequenas.
            return ListView.builder(
              padding: const EdgeInsets.only(bottom: 88), // espaço para o botão +
              itemCount: filtrados.length + 1,
              itemBuilder: (context, i) => i == 0
                  ? _topo(todos, recebidoMes, filtrados.isEmpty)
                  : ItemRecibo(
                      recibo: filtrados[i - 1],
                      onVisualizar: () => _visualizar(filtrados[i - 1]),
                      onEditar: () => _editar(filtrados[i - 1]),
                      onReceber: () => _receber(filtrados[i - 1]),
                      onCobrar: () => _cobrar(filtrados[i - 1]),
                    ),
            );
          },
        ),
      ),
    );
  }

  // Data de referência de "Atrasados", lida a cada build: virar o mês com o app aberto já atualiza.
  DateTime get _hoje => DateTime.now();

  Widget _topo(List<Recibo> todos, int recebidoMes, bool vazio) {
    final anos = {for (final r in todos) ?r.parcelaAno}.toList()..sort((a, b) => b - a);
    if (_ano != null && !anos.contains(_ano)) _ano = null; // o ano filtrado pode ter sumido após uma edição
    final hoje = _hoje;
    final emAberto = todos.fold(0, (soma, r) => soma + r.saldo);
    final abertos = todos.where((r) => !r.quitado).length;
    final atrasados = todos.where((r) => r.atrasado(hoje)).length;
    final recorrentes = RecibosRepo.recorrentesPendentes(todos, hoje).length;
    final clientes = {for (final r in todos) r.clienteId: r.clienteNome};
    if (_clienteId != null && !clientes.containsKey(_clienteId)) _clienteId = null;
    final alunos = <String, (String nome, String cliente)>{
      for (final r in todos)
        if (_clienteId == null || r.clienteId == _clienteId)
          chaveAluno(r.clienteId, r.parcelaNomeAluno ?? ''): (
            (r.parcelaNomeAluno ?? '').trim().isEmpty ? alunoNaoInformado : r.parcelaNomeAluno!.trim(),
            r.clienteNome,
          ),
    };
    if (_aluno != null && !alunos.containsKey(_aluno)) _aluno = null; // trocou o cliente ou o aluno sumiu
    int porNome(String a, String b) => normalizarNome(a).compareTo(normalizarNome(b));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Cabecalho(
          secao: 'DOCUMENTOS',
          titulo: 'Recibos',
          descricao: 'Consulte e edite os recibos dos seus clientes.',
        ),
        if (todos.isNotEmpty) _AvisoBackup(ultimo: _ultimoBackup, aoTocar: widget.aoIrParaBackup),
        Indicadores(
          [
            ('Recebido em ${mesesParcela[hoje.month - 1].toLowerCase()}', formatCurrency(recebidoMes), corPago),
            ('Em aberto e parciais ($abertos)', formatCurrency(emAberto), emAberto > 0 ? corPendente : null),
            ('Atrasados', '$atrasados', atrasados > 0 ? corErro : null),
            ('No arquivo', '${todos.length}', null),
          ],
          aoTocar: {
            'Em aberto e parciais ($abertos)': () => setState(() {
              _situacao = 'pendente';
            }),
            'Atrasados': () => setState(() {
              _situacao = 'atrasado';
            }),
          },
        ),
        if (recorrentes > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: FilledButton.tonalIcon(
              onPressed: _gerarRecorrentes,
              icon: const Icon(Icons.autorenew),
              label: Text('Gerar recibos do mês ($recorrentes)'),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _busca,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Buscar recibos',
              hintText: 'Cliente, aluno, descrição, nº ou CPF',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (valor, rotulo) in const [
                ('todos', 'Todos'),
                ('pendente', 'Em aberto'),
                ('parcial', 'Parciais'),
                ('atrasado', 'Atrasados'),
                ('quitado', 'Pagos'),
              ])
                ChoiceChip(
                  label: Text(rotulo),
                  selected: _situacao == valor,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _situacao = valor;
                  }),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int?>(
                  key: ValueKey('cliente ${clientes.keys.join(',')} $_clienteId'),
                  initialValue: _clienteId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Cliente'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Todos os clientes')),
                    for (final MapEntry(key: id, value: nome)
                        in clientes.entries.toList()..sort((a, b) => porNome(a.value, b.value)))
                      DropdownMenuItem(
                        value: id,
                        child: Text(nome, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _clienteId = v;
                    if (v != null && !(_aluno?.startsWith('$v|') ?? true)) _aluno = null; // aluno de outro cliente
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('aluno ${alunos.keys.join(',')} $_aluno'),
                  initialValue: _aluno,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Aluno'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Todos os alunos')),
                    for (final MapEntry(key: chave, value: (nome, cliente))
                        in alunos.entries.toList()
                          ..sort((a, b) => porNome('${a.value.$1} ${a.value.$2}', '${b.value.$1} ${b.value.$2}')))
                      DropdownMenuItem(
                        value: chave,
                        child: Text(_clienteId == null ? '$nome · $cliente' : nome, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _aluno = v;
                  }),
                ),
              ),
            ],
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
                  style: TextStyle(color: corTextoSecundario),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class ItemRecibo extends StatelessWidget {
  const ItemRecibo({
    super.key,
    required this.recibo,
    required this.onVisualizar,
    required this.onEditar,
    this.onReceber,
    this.onCobrar,
  });
  final Recibo recibo;
  final VoidCallback onVisualizar;
  final VoidCallback onEditar;
  final VoidCallback? onReceber; // pagamento rápido ou parcial, só com saldo
  final VoidCallback? onCobrar; // cobrança no WhatsApp, só com saldo

  @override
  Widget build(BuildContext context) {
    final r = recibo;
    final pequeno = TextStyle(color: corTextoSecundario, fontSize: 12);
    return DecoratedBox(
      decoration: BoxDecoration(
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
                    style: TextStyle(
                      color: corTextoSecundario,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .9,
                      fontFeatures: numerosTabulares,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    r.quitado
                        ? 'Quitado'
                        : r.atrasado(DateTime.now())
                        ? 'Atrasado'
                        : 'Saldo pendente',
                    style: TextStyle(
                      color: r.quitado
                          ? corPago
                          : r.atrasado(DateTime.now())
                          ? corErro
                          : corPendente,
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
                      style: r.notaFiscal ? TextStyle(color: corPago) : null,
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
                        style: TextStyle(color: corPendente, fontWeight: FontWeight.w600),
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
                      style: r.empresaAssinou ? TextStyle(color: corPago) : null,
                    ),
                    const TextSpan(text: ' · '),
                    TextSpan(
                      text: 'Cliente: ${r.clienteAssinou ? 'assinou' : 'pendente'}',
                      style: r.clienteAssinou ? TextStyle(color: corPago) : null,
                    ),
                  ],
                ),
              ),
              if (r.bloqueado)
                Text(
                  'Bloqueado por assinatura. Abra o recibo e desmarque todas as assinaturas para editar.',
                  style: pequeno,
                ),
              if (!r.quitado && (onReceber != null || onCobrar != null)) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (onReceber != null)
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: r.bloqueado ? null : onReceber,
                          style: botaoCompacto,
                          icon: const Icon(Icons.payments_outlined, size: 18),
                          label: const Text('Receber'),
                        ),
                      ),
                    if (onReceber != null && onCobrar != null) const SizedBox(width: 8),
                    if (onCobrar != null)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onCobrar,
                          style: botaoCompacto,
                          icon: const Icon(Icons.chat_outlined, size: 18),
                          label: const Text('Cobrar'),
                        ),
                      ),
                  ],
                ),
              ],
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

/// Lembrete no topo da lista: âmbar quando o último backup passou de 7 dias, vermelho depois de 30
/// ou quando nunca houve backup.
class _AvisoBackup extends StatelessWidget {
  const _AvisoBackup({required this.ultimo, this.aoTocar});
  final Future<DateTime?> ultimo;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DateTime?>(
      future: ultimo,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done || snap.hasError) return const SizedBox.shrink();
        final data = snap.data;
        final dias = data == null ? null : DateTime.now().difference(data).inDays;
        if (dias != null && dias <= diasLembreteBackup) return const SizedBox.shrink();
        final grave = dias == null || dias > diasAlertaBackup;
        final cor = grave ? corErro : corPendente;
        final texto = dias == null
            ? 'Nenhum backup exportado ainda. Toque para fazer o primeiro.'
            : grave
            ? 'Atenção: $dias dias sem backup. Toque para proteger seus dados agora.'
            : 'Faça um backup: o último foi ${haDias(dias)}.';
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Material(
            color: grave ? corErroFundo : corPendenteFundo,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: InkWell(
              onTap: aoTocar,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(grave ? Icons.warning_amber_rounded : Icons.backup_outlined, color: cor),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        texto,
                        style: TextStyle(color: cor, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
