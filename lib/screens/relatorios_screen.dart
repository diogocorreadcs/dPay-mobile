import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../db/clientes_repo.dart';
import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../db/recibos_repo.dart';
import '../db/relatorios_repo.dart';
import '../models/pagamento.dart';
import '../models/relatorio.dart';
import '../shared/money.dart';
import '../shared/relatorio_periodo.dart';
import '../shared/relatorios_pdf.dart';
import '../shared/transport_description.dart';
import '../shared/validation.dart';
import '../theme.dart';
import '../widgets/pagina.dart';
import '../widgets/pdf_acoes.dart';

/// Aba Relatórios: relatório por cliente (CustomerReportPage) e demonstrativo IRPF (IncomeTaxPage).
class RelatoriosScreen extends StatefulWidget {
  const RelatoriosScreen({super.key, required this.relatorios, required this.clientes});
  final RelatoriosRepo relatorios;
  final ClientesRepo clientes;

  @override
  State<RelatoriosScreen> createState() => _RelatoriosScreenState();
}

class _RelatoriosScreenState extends State<RelatoriosScreen> {
  String _secao = 'clientes';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'clientes', label: Text('Clientes')),
                  ButtonSegment(value: 'alunos', label: Text('Alunos')),
                  ButtonSegment(value: 'periodo', label: Text('Período')),
                  ButtonSegment(value: 'irpf', label: Text('IRPF')),
                ],
                selected: {_secao},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() {
                  _secao = s.first;
                }),
              ),
            ),
            Expanded(
              child: _secao == 'periodo'
                  ? RelatorioPeriodoView(recibos: RecibosRepo(widget.relatorios.db))
                  : _secao != 'irpf'
                  ? _RelatorioPorCliente(
                      key: ValueKey(_secao), // cada visão guarda os próprios filtros
                      relatorios: widget.relatorios,
                      clientes: widget.clientes,
                      porAluno: _secao == 'alunos',
                    )
                  : _DemonstrativoIrpf(relatorios: widget.relatorios),
            ),
          ],
        ),
      ),
    );
  }
}

final _apoio = TextStyle(color: corTextoSecundario);
final _pequeno = TextStyle(color: corTextoSecundario, fontSize: 12);
const _valor = TextStyle(fontWeight: FontWeight.w600, fontFeatures: numerosTabulares);

/// Valor com a quebra "Com NF · Sem NF" (TaxSummary do desktop). [pendente] pinta de âmbar se houver valor.
class _ResumoNf extends StatelessWidget {
  const _ResumoNf(this.rotulo, this.totais, {this.pendente = false});
  final String rotulo;
  final TotaisNf totais;
  final bool pendente;

  @override
  Widget build(BuildContext context) {
    final destaque = pendente && totais.total > 0;
    return Superficie(
      children: [
        Text(rotulo, style: _apoio),
        Text(
          formatCurrency(totais.total),
          style: _valor.copyWith(fontSize: 20, color: destaque ? corPendente : corTexto),
        ),
        Text(
          'Com NF ${formatCurrency(totais.comNf)}  ·  Sem NF ${formatCurrency(totais.semNf)}',
          style: _pequeno.copyWith(fontFeatures: numerosTabulares),
        ),
      ],
    );
  }
}

/// Estado vazio no meio da lista, com o título e a orientação do desktop.
class _Vazio extends StatelessWidget {
  const _Vazio(this.titulo, [this.texto]);
  final String titulo;
  final String? texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 32),
      child: Column(
        children: [
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          if (texto != null) Text(texto!, textAlign: TextAlign.center, style: _apoio),
        ],
      ),
    );
  }
}

/// Logo da empresa para os PDFs dos relatórios (nula se não houver).
Future<Uint8List?> _logo(RelatoriosRepo relatorios) async {
  final empresa = EmpresaRepo(relatorios.db);
  return logoDoPdf(empresa, await empresa.obter());
}

Widget _carregando() => const Padding(
  padding: EdgeInsets.all(32),
  child: Center(child: CircularProgressIndicator()),
);

Widget _erro(Object e) => Padding(
  padding: const EdgeInsets.all(16),
  child: Text(mensagemErro(e), style: TextStyle(color: corErro)),
);

// ---------------------------------------------------------------------------------------------
// Relatório por cliente

class _RelatorioPorCliente extends StatefulWidget {
  const _RelatorioPorCliente({super.key, required this.relatorios, required this.clientes, this.porAluno = false});
  final RelatoriosRepo relatorios;
  final ClientesRepo clientes;
  final bool porAluno;

  @override
  State<_RelatorioPorCliente> createState() => _RelatorioPorClienteState();
}

class _RelatorioPorClienteState extends State<_RelatorioPorCliente> {
  var _filtros = FiltrosRelatorio(anoParcela: DateTime.now().year);
  late final Future<List<int>> _anos = widget.relatorios.anosParcela();
  late Future<RelatorioClientes> _relatorio = _consultar(_filtros);

  Future<RelatorioClientes> _consultar(FiltrosRelatorio f) =>
      widget.relatorios.relatorioClientes(f, porAluno: widget.porAluno);

  void _aplicar(FiltrosRelatorio filtros) => setState(() {
    _filtros = filtros;
    _relatorio = _consultar(filtros);
  });

  Future<void> _abrirFiltros() async {
    final novos = await showModalBottomSheet<FiltrosRelatorio>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FolhaFiltros(
        filtros: _filtros,
        clientes: widget.clientes,
        relatorios: widget.relatorios,
        porAluno: widget.porAluno,
      ),
    );
    if (novos != null && mounted) _aplicar(novos);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Cabecalho(
          secao: 'ANÁLISE',
          titulo: widget.porAluno ? 'Relatório por aluno' : 'Relatório por cliente',
          descricao: widget.porAluno
              ? 'Pagamentos, saldos e calendário de parcelas de cada aluno, com o responsável.'
              : 'Pagamentos, saldos e calendário de parcelas de cada cliente.',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: FutureBuilder<List<int>>(
                  future: _anos,
                  builder: (context, snap) {
                    final anos = {...?snap.data, _filtros.anoParcela}.toList()..sort((a, b) => b - a);
                    return DropdownButtonFormField<int>(
                      key: ValueKey(anos.join(',')),
                      initialValue: _filtros.anoParcela,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Ano da parcela'),
                      items: [for (final a in anos) DropdownMenuItem(value: a, child: Text('$a'))],
                      onChanged: (a) {
                        if (a != null) _aplicar(_comAno(_filtros, a));
                      },
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _abrirFiltros,
                child: Text(_filtros.ativos == 0 ? 'Filtros' : 'Filtros (${_filtros.ativos})'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            '${_filtros.descricaoPeriodo}\nAno da parcela: ${_filtros.anoParcela} · ${_filtros.descricaoFiltros}',
            style: _pequeno,
          ),
        ),
        FutureBuilder<RelatorioClientes>(
          future: _relatorio,
          builder: (context, snap) {
            final r = snap.connectionState == ConnectionState.done ? snap.data : null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: BotoesPdf(
                    gerar: r == null
                        ? null
                        : () async => gerarRelatorioClientesPdf(r, logo: await _logo(widget.relatorios)),
                    nome: () => widget.porAluno
                        ? nomeArquivoRelatorioAlunos(DateTime.now())
                        : nomeArquivoRelatorioClientes(DateTime.now()),
                    titulo: 'Salvar PDF do relatório',
                  ),
                ),
                if (snap.hasError)
                  _erro(snap.error!)
                else if (r == null)
                  _carregando()
                else if (r.grupos.isEmpty)
                  const _Vazio(
                    'Nenhum recibo corresponde aos filtros',
                    'Altere o período, a forma de pagamento ou a situação.',
                  )
                else
                  ..._resultado(r),
              ],
            );
          },
        ),
      ],
    );
  }

  List<Widget> _resultado(RelatorioClientes r) => [
    _ResumoNf('Total contratado', r.contratado),
    _ResumoNf('Pago no período', r.pagoNoPeriodo),
    _ResumoNf('Em aberto', r.emAberto, pendente: true),
    for (final g in r.grupos) _GrupoDoCliente(g, ano: r.filtros.anoParcela),
  ];
}

FiltrosRelatorio _comAno(FiltrosRelatorio f, int ano) => FiltrosRelatorio(
  anoParcela: ano,
  clienteIds: f.clienteIds,
  alunos: f.alunos,
  limite: f.limite,
  dataInicio: f.dataInicio,
  dataFim: f.dataFim,
  forma: f.forma,
  situacao: f.situacao,
  notaFiscal: f.notaFiscal,
);

class _GrupoDoCliente extends StatelessWidget {
  const _GrupoDoCliente(this.grupo, {required this.ano});
  final GrupoCliente grupo;
  final int ano;

  @override
  Widget build(BuildContext context) {
    return Superficie(
      children: [
        Text(grupo.titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        if (grupo.subtitulo.isNotEmpty) Text(grupo.subtitulo, style: _pequeno),
        const SizedBox(height: 8),
        _Calendario(grupo.meses, cliente: grupo.titulo, ano: ano),
        for (final r in grupo.recibos) ...[const Divider(height: 24), _ReciboDoRelatorio(r)],
      ],
    );
  }
}

/// Faixa de 12 meses (AnnualCalendar do desktop): verde quitado, âmbar pendente, neutro sem recibo.
class _Calendario extends StatelessWidget {
  const _Calendario(this.meses, {required this.cliente, required this.ano});
  final List<SituacaoMes> meses;
  final String cliente;
  final int ano;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Calendário de recibos de $cliente em $ano',
      child: Row(
        children: [
          for (final (i, situacao) in meses.indexed)
            Expanded(
              child: Semantics(
                label:
                    '${mesesParcela[i]}: ${switch (situacao) {
                      SituacaoMes.quitado => 'Quitado',
                      SituacaoMes.pendente => 'Pendente',
                      SituacaoMes.semRecibo => 'Sem recibo',
                    }}',
                excludeSemantics: true,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: switch (situacao) {
                      SituacaoMes.quitado => corVerdeSuave,
                      SituacaoMes.pendente => corPendenteFundo,
                      SituacaoMes.semRecibo => corCanvas,
                    },
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    mesesParcela[i][0],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: switch (situacao) {
                        SituacaoMes.quitado => corPago,
                        SituacaoMes.pendente => corPendente,
                        SituacaoMes.semRecibo => corTextoSecundario,
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReciboDoRelatorio extends StatelessWidget {
  const _ReciboDoRelatorio(this.recibo);
  final ReciboRelatorio recibo;

  @override
  Widget build(BuildContext context) {
    final r = recibo;
    final quitado = r.falta == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(r.descricao, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            Text(
              quitado ? 'Quitado' : 'Saldo pendente',
              style: TextStyle(color: quitado ? corPago : corPendente, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        Text(
          'Parcela: ${mesesParcela[r.parcelaMes - 1]} de ${r.parcelaAno} · Emitido em ${dataBr(dataIso(r.criadoEm))}',
          style: _pequeno,
        ),
        Text(
          r.notaFiscal ? 'Nota fiscal emitida' : 'Sem nota fiscal',
          style: _pequeno.copyWith(color: r.notaFiscal ? corPago : null),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            style: const TextStyle(fontFeatures: numerosTabulares),
            children: [
              TextSpan(text: 'Contratado ${formatCurrency(r.valorTotal)}  ·  Pago ${formatCurrency(r.valorPago)}'),
              TextSpan(
                text: '  ·  Falta ${formatCurrency(r.falta)}',
                style: r.falta > 0 ? TextStyle(color: corPendente, fontWeight: FontWeight.w600) : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (r.pagamentosFiltrados.isEmpty) Text('Sem pagamentos registrados no período.', style: _pequeno),
        for (final p in r.pagamentosFiltrados) _LinhaPagamento(p),
      ],
    );
  }
}

class _LinhaPagamento extends StatelessWidget {
  const _LinhaPagamento(this.pagamento);
  final Pagamento pagamento;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text('${dataBr(pagamento.dataPagamento)} · ${pagamento.formaPagamento}', style: _pequeno)),
        Text(formatCurrency(pagamento.valor), style: _valor.copyWith(fontSize: 12)),
      ],
    );
  }
}

/// Os filtros além do ano da parcela. Devolve os filtros novos em "Aplicar".
class _FolhaFiltros extends StatefulWidget {
  const _FolhaFiltros({
    required this.filtros,
    required this.clientes,
    required this.relatorios,
    required this.porAluno,
  });
  final FiltrosRelatorio filtros;
  final ClientesRepo clientes;
  final RelatoriosRepo relatorios;
  final bool porAluno;

  @override
  State<_FolhaFiltros> createState() => _FolhaFiltrosState();
}

class _FolhaFiltrosState extends State<_FolhaFiltros> {
  late Set<int> _clienteIds = {...widget.filtros.clienteIds};
  late String? _inicio = widget.filtros.dataInicio;
  late String? _fim = widget.filtros.dataFim;
  late Set<String> _alunos = {...widget.filtros.alunos};
  late final _alunosDoAno = widget.relatorios.alunosDoAno(widget.filtros.anoParcela);
  late String _forma = widget.filtros.forma;
  late String _situacao = widget.filtros.situacao;
  late String _notaFiscal = widget.filtros.notaFiscal;
  late final _limite = TextEditingController(text: widget.filtros.limite?.toString() ?? '');

  @override
  void dispose() {
    _limite.dispose();
    super.dispose();
  }

  void _limpar() => setState(() {
    _clienteIds = {};
    _alunos = {};
    _inicio = null;
    _fim = null;
    _forma = 'Todas';
    _situacao = 'todos';
    _notaFiscal = 'todas';
    _limite.clear();
  });

  Future<void> _escolherClientes() async {
    final escolhidos = await showDialog<Set<int>>(
      context: context,
      builder: (_) => _EscolherVarios<int>(
        titulo: 'Clientes',
        dica: 'Buscar por nome ou CPF',
        vazio: 'Nenhum cliente encontrado.',
        selecionados: _clienteIds,
        itens: widget.clientes.listar().then(
          (lista) => [
            for (final c in lista)
              (id: c.id, titulo: c.nome, subtitulo: c.cpf.isEmpty ? null : maskCpf(c.cpf), busca: '${c.nome} ${c.cpf}'),
          ],
        ),
      ),
    );
    if (escolhidos == null) return;
    setState(() {
      _clienteIds = escolhidos;
      // Aluno de um cliente que saiu da seleção deixa de valer: não sobra combinação vazia sem motivo.
      if (escolhidos.isNotEmpty) _alunos.removeWhere((k) => !escolhidos.contains(int.parse(k.split('|').first)));
    });
  }

  Future<void> _escolherAlunos() async {
    final escolhidos = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _EscolherVarios<String>(
        titulo: 'Alunos',
        dica: 'Buscar por aluno ou responsável',
        vazio: 'Nenhum aluno encontrado neste ano.',
        selecionados: _alunos,
        itens: _alunosDoAno.then(
          (lista) => [
            for (final a in lista)
              if (_clienteIds.isEmpty || _clienteIds.contains(a.clienteId))
                (id: a.chave, titulo: a.nome, subtitulo: a.clienteNome, busca: '${a.nome} ${a.clienteNome}'),
          ],
        ),
      ),
    );
    if (escolhidos != null) {
      setState(() {
        _alunos = escolhidos;
      });
    }
  }

  Widget _data(String rotulo, String? valor, ValueChanged<String?> mudar) {
    return InkWell(
      onTap: () async {
        final d = await escolherData(context, valor == null ? DateTime.now() : DateTime.parse(valor), titulo: rotulo);
        if (d != null) mudar(dataIso(d));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: rotulo,
          suffixIcon: valor == null
              ? null
              : IconButton(tooltip: 'Limpar', icon: const Icon(Icons.close), onPressed: () => mudar(null)),
        ),
        child: Text(valor == null ? 'Qualquer data' : dataBr(valor)),
      ),
    );
  }

  Widget _opcoes(String rotulo, String valor, Map<String, String> opcoes, ValueChanged<String> mudar) {
    return DropdownButtonFormField<String>(
      initialValue: valor,
      isExpanded: true,
      decoration: InputDecoration(labelText: rotulo),
      items: [for (final MapEntry(:key, :value) in opcoes.entries) DropdownMenuItem(value: key, child: Text(value))],
      onChanged: (v) => setState(() {
        mudar(v!);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const RotuloSecao('Filtros do relatório'),
              OutlinedButton(
                onPressed: _escolherClientes,
                child: Text(_clienteIds.isEmpty ? 'Clientes: todos' : 'Clientes: ${_clienteIds.length} selecionado(s)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _escolherAlunos,
                child: Text(_alunos.isEmpty ? 'Alunos: todos' : 'Alunos: ${_alunos.length} selecionado(s)'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _data('Pagamento desde', _inicio, (v) => setState(() => _inicio = v))),
                  const SizedBox(width: 8),
                  Expanded(child: _data('Pagamento até', _fim, (v) => setState(() => _fim = v))),
                ],
              ),
              const SizedBox(height: 12),
              _opcoes('Forma de pagamento', _forma, {'Todas': 'Todas', for (final f in formasPagamento) f: f}, (v) {
                _forma = v;
              }),
              const SizedBox(height: 12),
              _opcoes('Situação', _situacao, situacoesRelatorio, (v) {
                _situacao = v;
              }),
              const SizedBox(height: 12),
              _opcoes('Nota fiscal', _notaFiscal, notasFiscaisRelatorio, (v) {
                _notaFiscal = v;
              }),
              const SizedBox(height: 12),
              TextField(
                controller: _limite,
                enabled: _clienteIds.isEmpty && _alunos.isEmpty,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                decoration: InputDecoration(
                  labelText: widget.porAluno ? 'Limite X alunos' : 'Limite X clientes',
                  hintText: 'Sem limite',
                  helperText: _clienteIds.isEmpty && _alunos.isEmpty
                      ? null
                      : 'O limite não vale com clientes ou alunos selecionados.',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  FiltrosRelatorio(
                    anoParcela: widget.filtros.anoParcela,
                    clienteIds: _clienteIds,
                    alunos: _alunos,
                    limite: int.tryParse(_limite.text),
                    dataInicio: _inicio,
                    dataFim: _fim,
                    forma: _forma,
                    situacao: _situacao,
                    notaFiscal: _notaFiscal,
                  ),
                ),
                child: const Text('Aplicar'),
              ),
              TextButton(onPressed: _limpar, child: const Text('Limpar filtros')),
            ],
          ),
        ),
      ),
    );
  }
}

typedef _Opcao<T> = ({T id, String titulo, String? subtitulo, String busca});

/// Seleção múltipla com busca (o seletor "Clientes" do desktop), usada para clientes e alunos. Nada marcado = todos.
class _EscolherVarios<T> extends StatefulWidget {
  const _EscolherVarios({
    required this.titulo,
    required this.dica,
    required this.vazio,
    required this.itens,
    required this.selecionados,
  });
  final String titulo;
  final String dica;
  final String vazio;
  final Future<List<_Opcao<T>>> itens;
  final Set<T> selecionados;

  @override
  State<_EscolherVarios<T>> createState() => _EscolherVariosState<T>();
}

class _EscolherVariosState<T> extends State<_EscolherVarios<T>> {
  late final _marcados = {...widget.selecionados};
  final _busca = TextEditingController();

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: Column(
          children: [
            TextField(
              controller: _busca,
              decoration: InputDecoration(hintText: widget.dica, prefixIcon: const Icon(Icons.search)),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<_Opcao<T>>>(
                future: widget.itens,
                builder: (context, snap) {
                  if (snap.hasError) return _erro(snap.error!);
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final termo = normalizarNome(_busca.text.trim());
                  final digitos = digitsOnly(termo);
                  final visiveis = [
                    for (final o in snap.data!)
                      if (termo.isEmpty ||
                          normalizarNome(o.busca).contains(termo) ||
                          (digitos.isNotEmpty && o.busca.contains(digitos)))
                        o,
                  ];
                  if (visiveis.isEmpty) return Center(child: Text(widget.vazio, style: _apoio));
                  return ListView(
                    children: [
                      for (final o in visiveis)
                        CheckboxListTile(
                          value: _marcados.contains(o.id),
                          title: Text(o.titulo),
                          subtitle: o.subtitulo == null ? null : Text(o.subtitulo!),
                          onChanged: (v) => setState(() {
                            if (v ?? false) {
                              _marcados.add(o.id);
                            } else {
                              _marcados.remove(o.id);
                            }
                          }),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _marcados.clear();
          }),
          child: const Text('Todos'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, _marcados), child: const Text('OK')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Demonstrativo IRPF

class _DemonstrativoIrpf extends StatefulWidget {
  const _DemonstrativoIrpf({required this.relatorios});
  final RelatoriosRepo relatorios;

  @override
  State<_DemonstrativoIrpf> createState() => _DemonstrativoIrpfState();
}

class _DemonstrativoIrpfState extends State<_DemonstrativoIrpf> {
  int _ano = DateTime.now().year;
  late Future<DemonstrativoIrpf> _dados = widget.relatorios.demonstrativoIrpf(_ano);

  Future<void> _copiar(DemonstrativoIrpf d) async {
    await Clipboard.setData(ClipboardData(text: d.resumo));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Resumo copiado para a área de transferência.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DemonstrativoIrpf>(
      future: _dados,
      builder: (context, snap) {
        final d = snap.connectionState == ConnectionState.done ? snap.data : null;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const Cabecalho(
              secao: 'ORGANIZAÇÃO ANUAL',
              titulo: 'Declaração de Imposto de Renda',
              descricao: 'Contratado e saldo usam o ano da parcela; recebimentos usam a data do pagamento.',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: ValueKey(d?.anosDisponiveis.join(',')),
                      initialValue: _ano,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Ano-calendário'),
                      items: [
                        for (final a in d?.anosDisponiveis ?? [_ano]) DropdownMenuItem(value: a, child: Text('$a')),
                      ],
                      onChanged: (a) {
                        if (a == null) return;
                        setState(() {
                          _ano = a;
                          _dados = widget.relatorios.demonstrativoIrpf(a);
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(onPressed: d == null ? null : () => _copiar(d), child: const Text('Copiar resumo')),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: BotoesPdf(
                gerar: d == null
                    ? null
                    : () async => gerarDemonstrativoIrpfPdf(d, logo: await _logo(widget.relatorios)),
                nome: () => nomeArquivoIrpf(_ano, DateTime.now()),
                titulo: 'Salvar PDF do demonstrativo',
              ),
            ),
            if (snap.hasError) _erro(snap.error!) else if (d == null) _carregando() else ..._conteudo(d),
          ],
        );
      },
    );
  }

  List<Widget> _conteudo(DemonstrativoIrpf d) => [
    _ResumoNf('Total contratado no ano', d.contratado),
    _ResumoNf('Total recebido no ano', d.recebido),
    _ResumoNf('Saldo pendente atual', d.pendente, pendente: true),
    Superficie(
      children: [
        Text('Clientes / recibos no período', style: _apoio),
        Text('${d.clientes.length} / ${d.recibos}', style: _valor.copyWith(fontSize: 20)),
      ],
    ),
    const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 0), child: RotuloSecao('Recebimentos por mês')),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text(
        'Valores separados conforme a nota fiscal vinculada ao recibo; agrupamento pela data do pagamento.',
        style: _pequeno,
      ),
    ),
    Superficie(
      children: [
        for (final (i, m) in d.meses.indexed) ...[
          if (i > 0) const Divider(height: 16),
          Row(
            children: [
              Expanded(child: Text(mesesParcela[m.mes - 1])),
              Text(formatCurrency(m.recebido.total), style: _valor),
            ],
          ),
          Text(
            'Com NF ${formatCurrency(m.recebido.comNf)}  ·  Sem NF ${formatCurrency(m.recebido.semNf)}  ·  '
            '${m.pagamentos} ${m.pagamentos == 1 ? 'pagamento' : 'pagamentos'}',
            style: _pequeno.copyWith(fontFeatures: numerosTabulares),
          ),
        ],
      ],
    ),
    const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 0), child: RotuloSecao('Detalhamento por cliente / pagador')),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text('Contratado e saldo usam o ano da parcela; recebido segue a data dos pagamentos.', style: _pequeno),
    ),
    if (d.clientes.isEmpty) const _Vazio('Nenhum lançamento neste ano-calendário.'),
    for (final c in d.clientes)
      Superficie(
        children: [
          Text(c.nome, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          Text(c.cpf.isEmpty ? 'CPF não informado' : 'CPF ${maskCpf(c.cpf)}', style: _pequeno),
          const SizedBox(height: 6),
          _LinhaNf('Recebido', c.recebido),
          _LinhaNf('Contratado', c.contratado),
          const SizedBox(height: 2),
          Text('${c.recibos.length} recibo(s) · ${c.pagamentos} pagamento(s)', style: _pequeno),
        ],
      ),
  ];
}

class _LinhaNf extends StatelessWidget {
  const _LinhaNf(this.rotulo, this.totais);
  final String rotulo;
  final TotaisNf totais;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$rotulo: com NF ${formatCurrency(totais.comNf)} · sem NF ${formatCurrency(totais.semNf)}',
      style: const TextStyle(fontFeatures: numerosTabulares),
    );
  }
}

/// Relatório consolidado por período (v1.2.0): datas, totais e exportação em PDF ou CSV.
class RelatorioPeriodoView extends StatefulWidget {
  const RelatorioPeriodoView({super.key, required this.recibos});
  final RecibosRepo recibos;

  @override
  State<RelatorioPeriodoView> createState() => _RelatorioPeriodoViewState();
}

class _RelatorioPeriodoViewState extends State<RelatorioPeriodoView> {
  late DateTime _inicio = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _fim = DateTime.now();
  late Future<RelatorioPeriodo> _relatorio = _consultar();

  Future<RelatorioPeriodo> _consultar() => consultarPeriodo(widget.recibos, dataIso(_inicio), dataIso(_fim));

  Future<void> _escolher(bool inicio) async {
    final d = await escolherData(context, inicio ? _inicio : _fim);
    if (d == null) return;
    setState(() {
      if (inicio) {
        _inicio = d;
      } else {
        _fim = d;
      }
      _relatorio = _consultar();
    });
  }

  Future<String> _empresa() async {
    try {
      return (await EmpresaRepo(widget.recibos.db).obter()).nomeExibicao;
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget data(String rotulo, DateTime valor, bool inicio) => Expanded(
      child: InkWell(
        onTap: () => _escolher(inicio),
        child: InputDecorator(
          decoration: InputDecoration(labelText: rotulo),
          child: Text(dataBr(dataIso(valor))),
        ),
      ),
    );
    return FutureBuilder<RelatorioPeriodo>(
      future: _relatorio,
      builder: (context, snap) {
        final r = snap.data;
        return ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(children: [data('De', _inicio, true), const SizedBox(width: 12), data('Até', _fim, false)]),
            ),
            if (snap.hasError)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(mensagemErro(snap.error!), style: TextStyle(color: corErro)),
              )
            else if (r == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              Indicadores([
                ('Recebido no período', formatCurrency(r.recebido), corPago),
                ('Em aberto', formatCurrency(r.emAberto), r.emAberto > 0 ? corPendente : null),
                ('Contratado', formatCurrency(r.contratado), null),
                ('Pagos / parciais / abertos', '${r.quitados} / ${r.parciais} / ${r.abertos}', null),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  'Recebido: pagamentos com data no período. Contratado e em aberto: recibos com a parcela '
                  '(competência) nos meses do período.',
                  style: _pequeno,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: BotoesPdf(
                  gerar: () async => gerarPdfPeriodo(r, empresa: await _empresa()),
                  nome: () => nomeArquivoPeriodo(r, 'pdf'),
                  titulo: 'Salvar relatório do período',
                  assunto: 'Relatório do período',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: BotoesPdf(
                  tipo: 'CSV',
                  gerar: () async => gerarCsvPeriodo(r),
                  nome: () => nomeArquivoPeriodo(r, 'csv'),
                  titulo: 'Salvar relatório do período (planilha)',
                  assunto: 'Relatório do período',
                ),
              ),
              Superficie(
                children: [
                  RotuloSecao('Recebimentos (${r.recebimentos.length})'),
                  if (r.recebimentos.isEmpty) Text('Nenhum pagamento no período.', style: _apoio),
                  for (final p in r.recebimentos)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${dataBr(p.data)} · ${p.recibo.clienteNome} · ${p.forma}'
                              '${p.observacao.isEmpty ? '' : '\n${p.observacao}'}',
                            ),
                          ),
                          Text(formatCurrency(p.valor), style: _valor),
                        ],
                      ),
                    ),
                ],
              ),
              Superficie(
                children: [
                  RotuloSecao('Recibos do período (${r.recibos.length})'),
                  if (r.recibos.isEmpty) Text('Nenhum recibo com parcela no período.', style: _apoio),
                  for (final x in r.recibos)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(child: Text('${x.codigo} · ${x.clienteNome}\n${x.parcela ?? ''}')),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(formatCurrency(x.valorTotal), style: _valor),
                              Text(
                                situacaoRecibo(x),
                                style: TextStyle(
                                  color: x.quitado ? corPago : corPendente,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
