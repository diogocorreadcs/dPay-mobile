import 'package:material_ui/material_ui.dart';

import '../db/catalogo_repo.dart';
import '../db/clientes_repo.dart';
import '../db/database.dart';
import '../db/recibos_repo.dart';
import '../models/cliente.dart';
import '../models/pagamento.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import '../shared/transport_description.dart';
import '../theme.dart';
import '../widgets/pagina.dart';

/// Abre o editor em tela cheia. [reciboId] edita; [repetirDe] cria a parcela do mês seguinte;
/// [duplicarDe] cria uma cópia do mesmo mês (sem pagamentos); [clienteId] já deixa o cliente
/// escolhido. Devolve true se salvou.
Future<bool> abrirEditorRecibo(
  BuildContext context, {
  required RecibosRepo recibos,
  required ClientesRepo clientes,
  int? reciboId,
  int? repetirDe,
  int? duplicarDe,
  int? clienteId,
}) async {
  final salvo = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => ReciboEditorScreen(
        recibos: recibos,
        clientes: clientes,
        reciboId: reciboId,
        repetirDe: repetirDe,
        duplicarDe: duplicarDe,
        clienteId: clienteId,
      ),
    ),
  );
  if (salvo != true) return false;
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Recibo salvo.')));
  }
  return true;
}

class ReciboEditorScreen extends StatefulWidget {
  const ReciboEditorScreen({
    super.key,
    required this.recibos,
    required this.clientes,
    this.reciboId,
    this.repetirDe,
    this.duplicarDe,
    this.clienteId,
  });
  final RecibosRepo recibos;
  final ClientesRepo clientes;
  final int? reciboId;
  final int? repetirDe;
  final int? duplicarDe;
  final int? clienteId;

  @override
  State<ReciboEditorScreen> createState() => _ReciboEditorScreenState();
}

class _LinhaPagamento {
  _LinhaPagamento({required this.data, String valor = '', this.forma = 'Pix', String observacao = ''})
    : valor = TextEditingController(text: valor),
      observacao = TextEditingController(text: observacao);

  factory _LinhaPagamento.de(Pagamento p) => _LinhaPagamento(
    data: DateTime.parse(p.dataPagamento),
    valor: centsToMoneyInput(p.valor),
    forma: p.formaPagamento,
    observacao: p.observacao,
  );

  DateTime data;
  final TextEditingController valor;
  final TextEditingController observacao;
  String forma;
}

class _ReciboEditorScreenState extends State<ReciboEditorScreen> {
  bool _carregando = true;
  String? _erroCarga;
  List<Cliente> _clientes = [];
  List<ItemCatalogo> _catalogo = [];
  bool _recorrente = false;
  Recibo? _original; // só na edição

  int? _clienteId;
  String _artigo = 'do';
  final _aluno = TextEditingController();
  int _mes = DateTime.now().month;
  final _ano = TextEditingController(text: '${DateTime.now().year}');
  final _descricao = TextEditingController();
  final _total = TextEditingController();
  bool _notaFiscal = false;
  final _pagamentos = <_LinhaPagamento>[];
  // Última descrição gerada pelo assistente: enquanto o texto for igual a ela, mudar a parcela o atualiza.
  String _ultimaSugestao = '';

  String? _erro;
  bool _salvando = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    for (final c in [
      _aluno,
      _ano,
      _descricao,
      _total,
      for (final l in _pagamentos) ...[l.valor, l.observacao],
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final clientes = await widget.clientes.listar();
      final catalogo = await CatalogoRepo(widget.recibos.db).listar();
      final origemId = widget.reciboId ?? widget.repetirDe ?? widget.duplicarDe;
      Recibo? recibo;
      var extrato = <Pagamento>[];
      if (origemId != null) {
        recibo = await widget.recibos.buscar(origemId);
        if (recibo == null) throw DpayErro('Este recibo não foi encontrado.');
        if (widget.reciboId != null && recibo.bloqueado) {
          throw DpayErro(
            'Este recibo possui assinatura registrada e não pode ser alterado. '
            'Volte à visualização e desmarque todas as assinaturas registradas para editar.',
          );
        }
        if (widget.reciboId != null) extrato = await widget.recibos.pagamentos(origemId);
      }
      if (!mounted) return;
      setState(() {
        _clientes = clientes;
        _catalogo = catalogo;
        _clienteId = recibo?.clienteId ?? widget.clienteId;
        if (recibo != null) _preencher(recibo, extrato);
        _carregando = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _erroCarga = mensagemErro(e);
          _carregando = false;
        });
      }
    }
  }

  void _preencher(Recibo r, List<Pagamento> extrato) {
    _artigo = r.parcelaArtigo ?? 'do';
    _aluno.text = r.parcelaNomeAluno ?? '';
    _total.text = centsToMoneyInput(r.valorTotal);
    _recorrente = r.recorrente;
    if (widget.duplicarDe != null) {
      // Duplicar: mesmo mês, descrição e valor; NF e extrato começam vazios.
      _mes = r.parcelaMes ?? _mes;
      if (r.parcelaAno != null) _ano.text = '${r.parcelaAno}';
      _descricao.text = r.descricao;
    } else if (widget.repetirDe != null) {
      // Repetir próximo mês: mesma família e valor; NF e extrato começam vazios, como no desktop.
      final agora = DateTime.now();
      final (mes, ano) = nextInstallment(r.parcelaMes ?? agora.month, r.parcelaAno ?? agora.year);
      _mes = mes;
      _ano.text = '$ano';
      _descricao.text = updateInstallmentDescription(r.descricao, mes, ano);
    } else {
      _original = r;
      _mes = r.parcelaMes ?? _mes;
      if (r.parcelaAno != null) _ano.text = '${r.parcelaAno}';
      _descricao.text = r.descricao;
      _notaFiscal = r.notaFiscal;
      _pagamentos.addAll(extrato.map(_LinhaPagamento.de));
    }
    _ultimaSugestao = _sugestao();
  }

  /// Preenche a descrição e o valor com um item do catálogo de serviços (Ajustes).
  Future<void> _usarCatalogo() async {
    final item = await showModalBottomSheet<ItemCatalogo>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final i in _catalogo)
              ListTile(
                title: Text(i.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: Text(formatCurrency(i.valor), style: const TextStyle(fontFeatures: numerosTabulares)),
                onTap: () => Navigator.pop(context, i),
              ),
          ],
        ),
      ),
    );
    if (item == null) return;
    setState(() {
      _descricao.text = item.descricao;
      _total.text = centsToMoneyInput(item.valor);
    });
  }

  String _sugestao() =>
      createTransportDescription(artigo: _artigo, nomeAluno: _aluno.text, mes: _mes, ano: _ano.text.trim());

  /// Chamado a cada mudança na parcela: só sobrescreve a descrição se ela ainda é a sugestão anterior.
  void _parcelaMudou() {
    final nova = _sugestao();
    if (_descricao.text.trim().isEmpty || _descricao.text == _ultimaSugestao) {
      _descricao.text = nova;
      _ultimaSugestao = nova;
    }
  }

  int get _totalCentavos => moneyToCents(_total.text);
  int get _pagoCentavos => _pagamentos.fold(0, (soma, l) => soma + moneyToCents(l.valor.text));

  void _adicionarPagamento() {
    final falta = _totalCentavos - _pagoCentavos;
    setState(() {
      _pagamentos.add(_LinhaPagamento(data: DateTime.now(), valor: falta > 0 ? centsToMoneyInput(falta) : ''));
    });
  }

  void _removerPagamento(_LinhaPagamento linha) {
    setState(() {
      _pagamentos.remove(linha);
    });
    // O TextField ainda usa o controller até o próximo frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      linha.valor.dispose();
      linha.observacao.dispose();
    });
  }

  Future<void> _salvar() async {
    final clienteId = _clienteId;
    if (clienteId == null) {
      setState(() {
        _erro = 'O recibo precisa estar vinculado a um cliente.';
      });
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      await widget.recibos.salvar(
        id: widget.reciboId,
        clienteId: clienteId,
        descricao: _descricao.text,
        valorTotal: _totalCentavos,
        notaFiscal: _notaFiscal,
        parcelaArtigo: _artigo,
        parcelaNomeAluno: _aluno.text,
        parcelaMes: _mes,
        parcelaAno: int.tryParse(_ano.text.trim()) ?? 0,
        recorrente: _recorrente,
        pagamentos: [
          for (final l in _pagamentos)
            (data: dataIso(l.data), valor: moneyToCents(l.valor.text), forma: l.forma, observacao: l.observacao.text),
        ],
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = mensagemErro(e);
          _salvando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = widget.reciboId != null ? 'Editar recibo' : 'Novo recibo';
    return Scaffold(
      appBar: AppBar(title: Text(_original == null ? titulo : '$titulo · ${_original!.codigo}')),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erroCarga != null
          ? Center(child: Text(_erroCarga!, textAlign: TextAlign.center))
          : _formulario(),
      bottomNavigationBar: _carregando || _erroCarga != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_erro != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(_erro!, style: TextStyle(color: corErro)),
                      ),
                    FilledButton(
                      onPressed: _salvando || _clientes.isEmpty ? null : _salvar,
                      child: const Text('Salvar recibo'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _formulario() {
    final sugestao = _sugestao();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const RotuloSecao('Dados do recibo'),
        if (_clientes.isEmpty)
          Text('Cadastre um cliente para continuar.', style: TextStyle(color: corPendente))
        else
          DropdownButtonFormField<int>(
            initialValue: _clienteId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Cliente *', hintText: 'Selecione um cliente'),
            items: [
              for (final c in _clientes)
                DropdownMenuItem(
                  value: c.id,
                  child: Text(c.nome, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() {
              _clienteId = v;
            }),
          ),
        const SizedBox(height: 20),

        const RotuloSecao('Parcela de transporte escolar'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'do', label: Text('do aluno')),
            ButtonSegment(value: 'da', label: Text('da aluna')),
          ],
          selected: {_artigo},
          onSelectionChanged: (s) => setState(() {
            _artigo = s.first;
            _parcelaMudou();
          }),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _aluno,
          decoration: const InputDecoration(labelText: 'Nome do(a) aluno(a)'),
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(_parcelaMudou),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<int>(
                initialValue: _mes,
                decoration: const InputDecoration(labelText: 'Mês da parcela'),
                items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(mesesParcela[m - 1]))],
                onChanged: (v) => setState(() {
                  _mes = v!;
                  _parcelaMudou();
                }),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _ano,
                decoration: const InputDecoration(labelText: 'Ano'),
                keyboardType: TextInputType.number,
                maxLength: 4,
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                onChanged: (_) => setState(_parcelaMudou),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'A sugestão aparece na descrição e continua editável.',
            style: TextStyle(color: corTextoSecundario, fontSize: 12),
          ),
        ),
        const SizedBox(height: 16),

        if (_catalogo.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: _usarCatalogo,
                icon: const Icon(Icons.playlist_add),
                label: const Text('Usar item do catálogo'),
              ),
            ),
          ),
        TextField(
          controller: _descricao,
          decoration: const InputDecoration(labelText: 'Descrição do serviço *'),
          textCapitalization: TextCapitalization.sentences,
          minLines: 3,
          maxLines: 6,
          onChanged: (_) => setState(() {}),
        ),
        if (sugestao.isNotEmpty && _descricao.text != sugestao)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() {
                _descricao.text = sugestao;
                _ultimaSugestao = sugestao;
              }),
              child: const Text('Usar sugestão da parcela'),
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _total,
          decoration: const InputDecoration(labelText: 'Valor total (R\$) *', hintText: '0,00'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        CheckboxListTile(
          value: _notaFiscal,
          onChanged: (v) => setState(() {
            _notaFiscal = v ?? false;
          }),
          title: const Text('Nota fiscal emitida para este recibo'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        CheckboxListTile(
          value: _recorrente,
          onChanged: (v) => setState(() {
            _recorrente = v ?? false;
          }),
          title: const Text('Recorrente mensal'),
          subtitle: const Text('No mês seguinte, a lista oferece "Gerar recibos do mês" com uma cópia deste.'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        const SizedBox(height: 12),

        const RotuloSecao('Extrato de pagamentos'),
        if (_pagamentos.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Adicione cada pagamento para detalhar data, valor e forma.',
              style: TextStyle(color: corTextoSecundario),
            ),
          ),
        for (final (i, linha) in _pagamentos.indexed) _pagamento(i, linha),
        OutlinedButton.icon(
          onPressed: _adicionarPagamento,
          icon: const Icon(Icons.add),
          label: const Text('Adicionar pagamento'),
        ),
        const SizedBox(height: 20),

        ResumoFinanceiro(total: _totalCentavos, pago: _pagoCentavos),
        Text(
          'Valores registrados em reais e armazenados em centavos.',
          style: TextStyle(color: corTextoSecundario, fontSize: 12),
        ),
      ],
    );
  }

  Widget _pagamento(int i, _LinhaPagamento linha) {
    return Container(
      key: ObjectKey(linha), // mantém o estado de cada campo ao remover um pagamento do meio
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
      decoration: BoxDecoration(
        color: corSuperficie,
        border: Border.all(color: corBorda),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                'Pagamento ${i + 1}',
                style: TextStyle(color: corTextoSecundario, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => _removerPagamento(linha),
                style: TextButton.styleFrom(foregroundColor: corErro),
                child: const Text('Remover'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final d = await escolherData(context, linha.data);
                          if (d != null) {
                            setState(() {
                              linha.data = d;
                            });
                          }
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Data'),
                          child: Text(dataBr(dataIso(linha.data))),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: linha.valor,
                        decoration: const InputDecoration(labelText: 'Valor (R\$)', hintText: '0,00'),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: linha.forma,
                  decoration: const InputDecoration(labelText: 'Forma de pagamento'),
                  items: [for (final f in formasPagamento) DropdownMenuItem(value: f, child: Text(f))],
                  onChanged: (v) => setState(() {
                    linha.forma = v!;
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: linha.observacao,
                  decoration: const InputDecoration(labelText: 'Observação (opcional)'),
                  maxLength: limiteObservacao,
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
