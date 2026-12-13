import 'package:material_ui/material_ui.dart';

import '../db/clientes_repo.dart';
import '../db/database.dart';
import '../db/recibos_repo.dart';
import '../models/cliente.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import '../shared/validation.dart';
import '../shared/whatsapp.dart';
import '../theme.dart';
import '../widgets/links.dart';
import '../widgets/pagina.dart';
import 'clientes_screen.dart';
import 'recibo_editor_screen.dart';
import 'recibo_visualizacao_screen.dart';
import 'recibos_screen.dart';

/// Ficha do cliente: contato, resumo, ações (novo recibo, editar, WhatsApp) e histórico de recibos.
class ClienteScreen extends StatefulWidget {
  const ClienteScreen({super.key, required this.cliente, required this.clientes, required this.recibos});
  final Cliente cliente;
  final ClientesRepo clientes;
  final RecibosRepo recibos;

  @override
  State<ClienteScreen> createState() => _ClienteScreenState();
}

class _ClienteScreenState extends State<ClienteScreen> {
  late Cliente _cliente = widget.cliente;
  late Future<List<Recibo>> _historico = widget.recibos.listar(clienteId: _cliente.id);

  /// Relê o cliente (resumo e contato) e o histórico; se o cliente foi excluído, volta para a lista.
  Future<void> _recarregar() async {
    final atual = (await widget.clientes.listar()).where((c) => c.id == _cliente.id).firstOrNull;
    if (!mounted) return;
    if (atual == null) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _cliente = atual;
      _historico = widget.recibos.listar(clienteId: atual.id);
    });
  }

  Future<void> _editar() async {
    final mensagem = await showDialog<String>(
      context: context,
      builder: (_) => ClienteDialog(clientes: widget.clientes, cliente: _cliente),
    );
    if (mensagem == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensagem)));
    await _recarregar();
  }

  Future<void> _novoRecibo() async {
    final criado = await abrirEditorRecibo(
      context,
      recibos: widget.recibos,
      clientes: widget.clientes,
      clienteId: _cliente.id,
    );
    if (criado && mounted) await _recarregar();
  }

  Future<void> _visualizar(Recibo r) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReciboVisualizacaoScreen(recibos: widget.recibos, clientes: widget.clientes, reciboId: r.id),
      ),
    );
    if (mounted) await _recarregar();
  }

  Future<void> _editarRecibo(Recibo r) async {
    final salvo = await abrirEditorRecibo(context, recibos: widget.recibos, clientes: widget.clientes, reciboId: r.id);
    if (salvo && mounted) await _recarregar();
  }

  @override
  Widget build(BuildContext context) {
    final c = _cliente;
    final contato = [
      maskPhone(c.telefone),
      if (c.cpf.isNotEmpty) 'CPF ${maskCpf(c.cpf)}',
    ].where((s) => s.isNotEmpty).join(' · ');
    final whatsapp = linkWhatsApp(c.telefone);
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder<List<Recibo>>(
        future: _historico,
        builder: (context, snap) {
          final recibos = snap.data ?? const <Recibo>[];
          final pago = recibos.fold(0, (s, r) => s + r.valorPago);
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Cabecalho(
                secao: 'CLIENTE',
                titulo: c.nome,
                descricao: [contato, c.endereco].where((s) => s.trim().isNotEmpty).join('\n'),
              ),
              Indicadores([
                ('Recibos', '${c.recibos}', null),
                ('Em aberto', formatCurrency(c.saldoEmAberto), c.saldoEmAberto > 0 ? corPendente : null),
                ('Total pago', formatCurrency(pago), null),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton(onPressed: _novoRecibo, child: const Text('Novo recibo')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(onPressed: _editar, child: const Text('Editar')),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: OutlinedButton(
                  onPressed: whatsapp == null ? null : () => abrirLink(context, whatsapp),
                  child: Text(whatsapp == null ? 'WhatsApp: cadastre o telefone com DDD' : 'Conversar no WhatsApp'),
                ),
              ),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: RotuloSecao('Histórico de recibos')),
              if (snap.hasError)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(mensagemErro(snap.error!), style: const TextStyle(color: corErro)),
                )
              else if (snap.connectionState != ConnectionState.done)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (recibos.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Nenhum recibo deste cliente ainda.', style: TextStyle(color: corTextoSecundario)),
                )
              else
                for (final r in recibos)
                  ItemRecibo(recibo: r, onVisualizar: () => _visualizar(r), onEditar: () => _editarRecibo(r)),
            ],
          );
        },
      ),
    );
  }
}
