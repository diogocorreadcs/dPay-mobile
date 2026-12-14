import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../db/catalogo_repo.dart';
import '../db/database.dart';
import '../shared/money.dart';
import '../theme.dart';
import 'pagina.dart';

/// Seção de Ajustes com os serviços padrão (descrição e valor) usados em "Usar item do catálogo".
class CatalogoServicos extends StatefulWidget {
  const CatalogoServicos({super.key, required this.db});
  final Database db;

  @override
  State<CatalogoServicos> createState() => _CatalogoServicosState();
}

class _CatalogoServicosState extends State<CatalogoServicos> {
  late final _repo = CatalogoRepo(widget.db);
  late Future<List<ItemCatalogo>> _itens = _repo.listar();

  void _recarregar() => setState(() {
    _itens = _repo.listar();
  });

  Future<void> _editar([ItemCatalogo? item]) async {
    final salvo = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoItem(repo: _repo, item: item),
    );
    if (salvo == true && mounted) _recarregar();
  }

  Future<void> _excluir(ItemCatalogo item) async {
    final avisos = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir serviço'),
        content: Text('Excluir "${item.descricao}" do catálogo? Os recibos já emitidos não mudam.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _repo.excluir(item.id);
    } catch (e) {
      avisos.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
    }
    if (mounted) _recarregar();
  }

  @override
  Widget build(BuildContext context) {
    return Superficie(
      children: [
        const RotuloSecao('Catálogo de serviços'),
        Text(
          'Serviços com descrição e valor padrão. No recibo novo, "Usar item do catálogo" preenche os dois.',
          style: TextStyle(color: corTextoSecundario),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<ItemCatalogo>>(
          future: _itens,
          builder: (context, snap) {
            if (snap.hasError) return Text(mensagemErro(snap.error!), style: TextStyle(color: corErro));
            final itens = snap.data ?? const [];
            // Material próprio: o ListTile pinta o toque nele, e não atrás do fundo da Superficie.
            return Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final i in itens)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(i.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(formatCurrency(i.valor), style: const TextStyle(fontFeatures: numerosTabulares)),
                      onTap: () => _editar(i),
                      trailing: IconButton(
                        tooltip: 'Excluir',
                        onPressed: () => _excluir(i),
                        icon: Icon(Icons.delete_outline, color: corErro),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _editar(),
          icon: const Icon(Icons.add),
          label: const Text('Adicionar serviço'),
        ),
      ],
    );
  }
}

class _DialogoItem extends StatefulWidget {
  const _DialogoItem({required this.repo, this.item});
  final CatalogoRepo repo;
  final ItemCatalogo? item;

  @override
  State<_DialogoItem> createState() => _DialogoItemState();
}

class _DialogoItemState extends State<_DialogoItem> {
  late final _descricao = TextEditingController(text: widget.item?.descricao ?? '');
  late final _valor = TextEditingController(text: widget.item == null ? '' : centsToMoneyInput(widget.item!.valor));
  String? _erro;

  @override
  void dispose() {
    _descricao.dispose();
    _valor.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    try {
      await widget.repo.salvar(id: widget.item?.id, descricao: _descricao.text, valor: moneyToCents(_valor.text));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _erro = mensagemErro(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item == null ? 'Novo serviço' : 'Editar serviço'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _descricao,
            decoration: const InputDecoration(labelText: 'Descrição *'),
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 4,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _valor,
            decoration: const InputDecoration(labelText: 'Valor (R\$) *', hintText: '0,00'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: corErro)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
