import 'package:material_ui/material_ui.dart';

import '../db/clientes_repo.dart';
import '../db/database.dart';
import '../db/recibos_repo.dart';
import '../models/cliente.dart';
import '../shared/money.dart';
import '../shared/validation.dart';
import '../theme.dart';
import '../widgets/pagina.dart';
import 'cliente_screen.dart';
import 'recibo_editor_screen.dart';

class ClientesScreen extends StatefulWidget {
  const ClientesScreen({super.key, required this.clientes, required this.recibos});
  final ClientesRepo clientes;
  final RecibosRepo recibos;

  @override
  State<ClientesScreen> createState() => _ClientesScreenState();
}

class _ClientesScreenState extends State<ClientesScreen> {
  final _busca = TextEditingController();
  late Future<List<Cliente>> _lista = widget.clientes.listar();

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  void _recarregar() => setState(() {
    _lista = widget.clientes.listar(_busca.text);
  });

  Future<void> _abrirDialogo([Cliente? cliente]) async {
    final mensagem = await showDialog<String>(
      context: context,
      builder: (_) => ClienteDialog(clientes: widget.clientes, cliente: cliente),
    );
    if (mensagem == null || !mounted) return;
    _recarregar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensagem)));
  }

  Future<void> _abrirFicha(Cliente c) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ClienteScreen(cliente: c, clientes: widget.clientes, recibos: widget.recibos),
      ),
    );
    if (mounted) _recarregar(); // pode ter editado, excluído ou criado recibos lá dentro
  }

  Future<void> _criarRecibo(Cliente c) async {
    final criado = await abrirEditorRecibo(
      context,
      recibos: widget.recibos,
      clientes: widget.clientes,
      clienteId: c.id,
    );
    if (criado && mounted) _recarregar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _abrirDialogo,
        tooltip: 'Novo cliente',
        child: const Icon(Icons.person_add),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Cabecalho(
              secao: 'RELACIONAMENTO',
              titulo: 'Clientes',
              descricao: 'Contatos, recibos e histórico de cada família.',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TextField(
                controller: _busca,
                onChanged: (_) => _recarregar(),
                decoration: const InputDecoration(
                  labelText: 'Buscar clientes',
                  hintText: 'Nome, CPF, telefone ou endereço',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Cliente>>(
                future: _lista,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Center(child: Text(mensagemErro(snap.error!), textAlign: TextAlign.center));
                  }
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final lista = snap.data!;
                  if (lista.isEmpty) {
                    return Center(
                      child: Text(
                        _busca.text.trim().isEmpty
                            ? 'Nenhum cliente cadastrado.\nToque em + para cadastrar.'
                            : 'Nenhum cliente encontrado.',
                        textAlign: TextAlign.center,
                      ),
                    );
                  }
                  final comSaldo = lista.where((c) => c.saldoEmAberto > 0).length;
                  final emAberto = lista.fold(0, (soma, c) => soma + c.saldoEmAberto);
                  return Column(
                    children: [
                      Indicadores([
                        ('Clientes', '${lista.length}', null),
                        ('Com saldo', '$comSaldo', comSaldo > 0 ? corPendente : null),
                        ('Em aberto', formatCurrency(emAberto), emAberto > 0 ? corPendente : null),
                      ]),
                      const Divider(),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 88), // espaço para o botão +
                          itemCount: lista.length,
                          separatorBuilder: (_, _) => const Divider(),
                          itemBuilder: (context, i) => _itemCliente(lista[i]),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemCliente(Cliente c) {
    final contato = [maskPhone(c.telefone), maskCpf(c.cpf)].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      title: Text(c.nome, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (contato.isNotEmpty) TextSpan(text: '$contato\n'),
            TextSpan(text: c.recibos == 0 ? 'Sem recibos' : '${c.recibos} ${c.recibos == 1 ? 'recibo' : 'recibos'}'),
            if (c.saldoEmAberto > 0)
              TextSpan(
                text: ' · ${formatCurrency(c.saldoEmAberto)} em aberto',
                style: const TextStyle(color: corPendente, fontWeight: FontWeight.w600),
              ),
          ],
        ),
      ),
      trailing: FilledButton(onPressed: () => _criarRecibo(c), style: botaoCompacto, child: const Text('Criar recibo')),
      onTap: () => _abrirFicha(c),
    );
  }
}

/// Cadastro e edição. Devolve a mensagem de sucesso, ou null se cancelado.
class ClienteDialog extends StatefulWidget {
  const ClienteDialog({super.key, required this.clientes, this.cliente});
  final ClientesRepo clientes;
  final Cliente? cliente; // null = novo

  @override
  State<ClienteDialog> createState() => _ClienteDialogState();
}

class _ClienteDialogState extends State<ClienteDialog> {
  late final _nome = TextEditingController(text: widget.cliente?.nome);
  late final _cpf = TextEditingController(text: maskCpf(widget.cliente?.cpf ?? ''));
  late final _telefone = TextEditingController(text: maskPhone(widget.cliente?.telefone ?? ''));
  late final _endereco = TextEditingController(text: widget.cliente?.endereco);
  String? _erro;
  bool _salvando = false;

  @override
  void dispose() {
    _nome.dispose();
    _cpf.dispose();
    _telefone.dispose();
    _endereco.dispose();
    super.dispose();
  }

  Future<void> _executar(Future<void> Function() acao, String sucesso) async {
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      await acao();
      if (mounted) Navigator.pop(context, sucesso);
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = mensagemErro(e);
          _salvando = false;
        });
      }
    }
  }

  Future<void> _salvar() {
    final c = widget.cliente;
    if (c == null) {
      return _executar(
        () =>
            widget.clientes.criar(nome: _nome.text, cpf: _cpf.text, telefone: _telefone.text, endereco: _endereco.text),
        'Cliente cadastrado.',
      );
    }
    return _executar(
      () => widget.clientes.atualizar(
        c.id,
        nome: _nome.text,
        cpf: _cpf.text,
        telefone: _telefone.text,
        endereco: _endereco.text,
      ),
      'Cliente atualizado.',
    );
  }

  Future<void> _excluir() async {
    final c = widget.cliente!;
    // Com recibos vinculados o repositório recusa com a mensagem do desktop; sem recibos, confirma antes.
    if (c.recibos == 0) {
      final confirmado = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Excluir cliente'),
          content: Text('Excluir "${c.nome}"? Esta ação não pode ser desfeita.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(backgroundColor: corErro),
              child: const Text('Excluir'),
            ),
          ],
        ),
      );
      if (confirmado != true || !mounted) return;
    }
    await _executar(() => widget.clientes.excluir(c.id), 'Cliente excluído.');
  }

  @override
  Widget build(BuildContext context) {
    final editando = widget.cliente != null;
    return AlertDialog(
      title: Text(editando ? 'Editar cliente' : 'Novo cliente'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            TextField(
              controller: _nome,
              decoration: const InputDecoration(labelText: 'Nome'),
              textCapitalization: TextCapitalization.words,
              autofocus: !editando,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cpf,
              decoration: const InputDecoration(labelText: 'CPF (opcional)', hintText: '000.000.000-00'),
              keyboardType: TextInputType.number,
              inputFormatters: [Mascara(maskCpf)],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _telefone,
              decoration: const InputDecoration(labelText: 'Telefone (opcional)', hintText: '(00) 00000-0000'),
              keyboardType: TextInputType.phone,
              inputFormatters: [Mascara(maskPhone)],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _endereco,
              decoration: const InputDecoration(labelText: 'Endereço (opcional)'),
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_erro!, style: const TextStyle(color: corErro)),
              ),
            if (editando) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _salvando ? null : _excluir,
                style: OutlinedButton.styleFrom(foregroundColor: corErro),
                child: const Text('Excluir cliente'),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _salvando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
