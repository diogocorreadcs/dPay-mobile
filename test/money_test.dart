import 'package:dpay_mobile/shared/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('moneyToCents aceita formatos brasileiros e americanos', () {
    const casos = {
      '1.234,56': 123456,
      '1234,56': 123456,
      '1234,5': 123450,
      '1234,': 123400,
      '1234.56': 123456,
      '1,234.56': 123456,
      '1.234': 123400, // milhar
      '12,345': 1234500, // milhar
      '1.234.567,89': 123456789,
      '1.234.567': 123456700,
      'R\$ 10': 1000,
      ' 0,05 ': 5,
    };
    casos.forEach((entrada, esperado) => expect(moneyToCents(entrada), esperado, reason: entrada));
  });

  test('moneyToCents devolve 0 para entrada inválida', () {
    for (final entrada in ['', 'abc', '-5', '12345,678', '1.2.3', '1,2.345', '12.34,56', '99999999999999']) {
      expect(moneyToCents(entrada), 0, reason: entrada);
    }
  });

  test('formatação pt-BR', () {
    expect(centsToMoneyInput(0), '0,00');
    expect(centsToMoneyInput(5), '0,05');
    expect(centsToMoneyInput(123456), '1.234,56');
    expect(centsToMoneyInput(123456789), '1.234.567,89');
    expect(formatCurrency(123456), 'R\$ 1.234,56');
    expect(formatCurrency(-100), '-R\$ 1,00');
  });

  test('ida e volta', () {
    for (final c in [1, 99, 100, 123456, 100000000]) {
      expect(moneyToCents(centsToMoneyInput(c)), c);
    }
  });
}
