import 'package:material_ui/material_ui.dart';

import '../db/database.dart';
import '../db/recibos_repo.dart';
import '../models/pagamento.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import '../theme.dart';
import 'pagina.dart';

/// Folha de "Receber pagamento": quitar com um toque ou lançar um valor parcial, com Pago e Falta
/// recalculados enquanto digita. Devolve true quando um pagamento foi registrado.
Future<bool> receberPagamento(BuildContext context, RecibosRepo recibos, Recibo recibo) async {
  if (recibo.bloqueado) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Desmarque as assinaturas antes de alterar este recibo.')));
    return false;
  }
  final registrado = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true, // sobe junto com o teclado
    showDragHandle: true,
    builder: (_) => _FolhaPagamento(recibos: recibos, recibo: recibo),
  );
  return registrado == true;
}

class _FolhaPagamento extends StatefulWidget {
  const _FolhaPagamento({required this.recibos, required this.recibo});
  final RecibosRepo recibos;
  final Recibo recibo;

  @override
  State<_FolhaPagamento> createState() => _FolhaPagamentoState();
}

class _FolhaPagamentoState extends State<_FolhaPagamento> {
  late final _valor = TextEditingController(text: centsToMoneyInput(widget.recibo.saldo));
  final _observacao = TextEditingController();
  DateTime _data = DateTime.now();
  String _forma = formasPagamento.first;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _valor.dispose();
    _observacao.dispose();
    super.dispose();
  }

  Future<void> _registrar({required bool quitar}) async {
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      final valor = quitar ? null : moneyToCents(_valor.text);
      if (valor != null && valor <= 0) throw DpayErro('Informe o valor recebido.');
      await widget.recibos.registrarPagamento(
        widget.recibo.id,
        valor: valor,
        data: dataIso(_data),
        forma: _forma,
        observacao: _observacao.text,
      );
      if (!mounted) return;
      final pago = quitar ? widget.recibo.saldo : valor!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            pago >= widget.recibo.saldo
                ? 'Recibo quitado: ${formatCurrency(pago)} recebido.'
                : 'Pagamento de ${formatCurrency(pago)} registrado. Falta ${formatCurrency(widget.recibo.saldo - pago)}.',
          ),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _salvando = false;
        _erro = mensagemErro(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recibo;
    final digitado = moneyToCents(_valor.text);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Receber pagamento',
              style: TextStyle(color: corTexto, fontSize: 20, fontWeight: FontWeight.w600),
            ),
            Text('${r.codigo} · ${r.clienteNome}', style: TextStyle(color: corTextoSecundario)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _salvando ? null : () => _registrar(quitar: true),
              icon: const Icon(Icons.done_all),
              label: Text('Quitar ${formatCurrency(r.saldo)}'),
            ),
            const SizedBox(height: 16),
            Text(
              'Data, forma e observação abaixo valem para os dois botões.',
              style: TextStyle(color: corTextoSecundario, fontSize: 12),
            ),
            const SizedBox(height: 8),
            const RotuloSecao('Ou registre um pagamento parcial'),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _valor,
                    decoration: const InputDecoration(labelText: 'Valor (R\$)', hintText: '0,00'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final d = await escolherData(context, _data);
                      if (d != null) {
                        setState(() {
                          _data = d;
                        });
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Data'),
                      child: Text(dataBr(dataIso(_data))),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _forma,
              decoration: const InputDecoration(labelText: 'Forma de pagamento'),
              items: [for (final f in formasPagamento) DropdownMenuItem(value: f, child: Text(f))],
              onChanged: (v) => setState(() {
                _forma = v!;
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _observacao,
              decoration: const InputDecoration(labelText: 'Observação (opcional)', hintText: 'Ex.: pagou na escola'),
              maxLength: limiteObservacao,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
            ),
            const SizedBox(height: 12),
            // Como fica o recibo com este pagamento: o mesmo Total / Pago / Falta da visualização.
            ResumoFinanceiro(total: r.valorTotal, pago: r.valorPago + (digitado > 0 ? digitado : 0)),
            if (digitado > r.saldo)
              Text('O valor passa do que falta (${formatCurrency(r.saldo)}).', style: TextStyle(color: corErro)),
            if (_erro != null) Text(_erro!, style: TextStyle(color: corErro)),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _salvando || digitado <= 0 || digitado > r.saldo ? null : () => _registrar(quitar: false),
              child: const Text('Registrar pagamento parcial'),
            ),
          ],
        ),
      ),
    );
  }
}
