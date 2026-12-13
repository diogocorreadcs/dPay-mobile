// Porta do src/shared/money.ts do dPay desktop. Valores sempre em centavos (int).

final _naoMoeda = RegExp(r'[^\d,.]');
final _naoDigito = RegExp(r'\D');
final _grupoInicial = RegExp(r'^\d{1,3}$');
final _grupoMilhar = RegExp(r'^\d{3}$');

/// Converte texto digitado ("1.234,56", "1234.5", "R$ 10") em centavos.
/// Entrada inválida, negativa ou ambígua devolve 0 (quem chama trata 0 como inválido).
int moneyToCents(String value) {
  if (value.contains('-')) return 0;
  final s = value.trim().replaceAll(_naoMoeda, '');
  if (!s.contains(RegExp(r'\d'))) return 0;

  final comma = s.lastIndexOf(',');
  final dot = s.lastIndexOf('.');
  final sep = comma > dot ? comma : dot;
  var whole = s;
  var fraction = '';

  if (comma >= 0 && dot >= 0) {
    whole = s.substring(0, sep);
    fraction = s.substring(sep + 1);
    if (fraction.isEmpty || fraction.length > 2 || !_agrupadoValido(whole)) return 0;
  } else if (sep >= 0) {
    final head = s.substring(0, sep);
    final tail = s.substring(sep + 1);
    final count = s.split(s[sep]).length - 1;
    if (count > 1) {
      if (!_agrupadoValido(s)) return 0; // "1.234.567": só separador de milhar
    } else if (tail.length <= 2) {
      whole = head;
      fraction = tail;
    } else if (tail.length == 3 && _grupoInicial.hasMatch(head)) {
      // "1.234": separador de milhar, whole = s
    } else {
      return 0;
    }
  }

  final digits = whole.replaceAll(_naoDigito, '');
  if (digits.length > 13) return 0; // mesmo teto prático do Number.isSafeInteger do desktop
  return int.parse(digits.isEmpty ? '0' : digits) * 100 + int.parse(fraction.padRight(2, '0'));
}

bool _agrupadoValido(String value) {
  final grupos = value.split(RegExp('[,.]'));
  return _grupoInicial.hasMatch(grupos.first) && grupos.skip(1).every(_grupoMilhar.hasMatch);
}

/// 123456 -> "1.234,56" (para preencher campos de edição).
String centsToMoneyInput(int cents) {
  final abs = cents.abs();
  final reais = (abs ~/ 100).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '${cents < 0 ? '-' : ''}$reais,${(abs % 100).toString().padLeft(2, '0')}';
}

/// 123456 -> "R$ 1.234,56" (espaço não separável, igual ao Intl pt-BR).
String formatCurrency(int cents) => cents < 0 ? '-R\$ ${centsToMoneyInput(-cents)}' : 'R\$ ${centsToMoneyInput(cents)}';
