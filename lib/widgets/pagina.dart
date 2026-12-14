import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/money.dart';
import '../theme.dart';

/// Topo das telas principais, como no desktop: seção em caixa alta, título e linha de apoio.
class Cabecalho extends StatelessWidget {
  const Cabecalho({super.key, required this.secao, required this.titulo, this.descricao});
  final String secao;
  final String titulo;
  final String? descricao;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            secao,
            style: TextStyle(color: corTextoSecundario, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .9),
          ),
          const SizedBox(height: 4),
          Text(
            titulo,
            style: TextStyle(color: corTexto, fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -.6),
          ),
          if (descricao != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(descricao!, style: TextStyle(color: corTextoSecundario)),
            ),
        ],
      ),
    );
  }
}

/// Faixa de indicadores no topo das listas (ex.: "Clientes na lista", "Saldo em aberto").
/// Com mais de 3, vira uma grade de 2 colunas (4 valores lado a lado não cabem num celular).
class Indicadores extends StatelessWidget {
  const Indicadores(this.itens, {super.key, this.aoTocar = const {}});
  final List<(String rotulo, String valor, Color? cor)> itens;
  final Map<String, VoidCallback> aoTocar; // pelo rótulo: indicador que aplica um filtro

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: corSuperficie,
        border: Border.all(color: corBorda),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Wrap(
        runSpacing: 10,
        children: [
          for (final (rotulo, valor, cor) in itens)
            FractionallySizedBox(
              widthFactor: itens.length > 3 ? 1 / 2 : 1 / itens.length,
              child: InkWell(
                onTap: aoTocar[rotulo],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(rotulo, style: TextStyle(color: corTextoSecundario, fontSize: 12)),
                    Text(
                      valor,
                      style: TextStyle(
                        color: cor ?? corTexto,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontFeatures: numerosTabulares,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Superfície plana com borda, uma por seção (sem card dentro de card).
class Superficie extends StatelessWidget {
  const Superficie({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: corSuperficie,
        border: Border.all(color: corBorda),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// "hoje", "há 1 dia", "há 12 dias".
String haDias(int dias) => dias <= 0 ? 'hoje' : (dias == 1 ? 'há 1 dia' : 'há $dias dias');

/// Aplica uma máscara (maskCpf, maskPhone, maskCnpj) enquanto digita.
class Mascara extends TextInputFormatter {
  Mascara(this.mascara);
  final String Function(String) mascara;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final texto = mascara(newValue.text);
    // shortcut: cursor sempre vai para o fim; editar no meio do número reposiciona. Melhorar se incomodar.
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
  }
}

/// Rótulo de seção em caixa alta ("RECIBO PARA", "EXTRATO DE PAGAMENTOS").
class RotuloSecao extends StatelessWidget {
  const RotuloSecao(this.texto, {super.key});
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        texto.toUpperCase(),
        style: TextStyle(color: corTextoSecundario, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .9),
      ),
    );
  }
}

/// Total / Pago / Falta, com o "Falta" em âmbar enquanto houver saldo (como no desktop).
class ResumoFinanceiro extends StatelessWidget {
  const ResumoFinanceiro({super.key, required this.total, required this.pago});
  final int total;
  final int pago;

  @override
  Widget build(BuildContext context) {
    final falta = total > pago ? total - pago : 0;
    return Column(
      children: [
        _LinhaValor('Total', total),
        _LinhaValor('Pago', pago),
        _LinhaValor('Falta', falta, pendente: falta > 0),
      ],
    );
  }
}

class _LinhaValor extends StatelessWidget {
  const _LinhaValor(this.rotulo, this.centavos, {this.pendente = false});
  final String rotulo;
  final int centavos;
  final bool pendente;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: pendente ? corPendenteFundo : corSuperficie,
        border: Border.all(color: pendente ? corPendenteBorda : corBorda),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Text(rotulo, style: TextStyle(color: corTextoSecundario)),
          const Spacer(),
          Text(
            formatCurrency(centavos),
            style: TextStyle(
              color: pendente ? corPendente : corTexto,
              fontWeight: FontWeight.w600,
              fontFeatures: numerosTabulares,
            ),
          ),
        ],
      ),
    );
  }
}

/// Calendário para escolher uma data (pagamentos).
Future<DateTime?> escolherData(BuildContext context, DateTime inicial, {String titulo = 'Data do pagamento'}) {
  // shortcut: meses do calendário em inglês (flutter_localizations ainda usa o Material antigo,
  // não o material_ui); trocar quando houver localização compatível. Só calendário, sem digitar mm/dd.
  return showDatePicker(
    context: context,
    initialDate: inicial,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    initialEntryMode: DatePickerEntryMode.calendarOnly,
    helpText: titulo,
    cancelText: 'Cancelar',
    confirmText: 'OK',
  );
}

/// Fundo branco atrás de logos e assinaturas no tema escuro: são PNGs de traço escuro e fundo transparente.
Widget emPapel(Widget imagem) => temaEscuro
    ? DecoratedBox(
        decoration: BoxDecoration(color: corPapel, borderRadius: BorderRadius.circular(4)),
        child: Padding(padding: const EdgeInsets.all(4), child: imagem),
      )
    : imagem;
