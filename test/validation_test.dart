import 'package:dpay_mobile/shared/validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CPF', () {
    expect(isValidCpf('529.982.247-25'), isTrue);
    expect(isValidCpf('52998224725'), isTrue);
    expect(isValidCpf('529.982.247-24'), isFalse);
    expect(isValidCpf('111.111.111-11'), isFalse);
    expect(isValidCpf('5299822472'), isFalse);
    expect(isValidCpf(''), isFalse);
  });

  test('CNPJ', () {
    expect(isValidCnpj('11.222.333/0001-81'), isTrue);
    expect(isValidCnpj('11.222.333/0001-80'), isFalse);
    expect(isValidCnpj('00.000.000/0000-00'), isFalse);
    expect(isValidCnpj('1122233300018'), isFalse);
  });

  test('máscaras progressivas', () {
    expect(maskCpf('5'), '5');
    expect(maskCpf('5299'), '529.9');
    expect(maskCpf('5299822'), '529.982.2');
    expect(maskCpf('52998224725'), '529.982.247-25');
    expect(maskCpf('529982247259999'), '529.982.247-25');

    expect(maskPhone(''), '');
    expect(maskPhone('1'), '(1');
    expect(maskPhone('119'), '(11) 9');
    expect(maskPhone('1134567890'), '(11) 3456-7890');
    expect(maskPhone('11987654321'), '(11) 98765-4321');

    expect(maskCnpj('112'), '11.2');
    expect(maskCnpj('11222333000181'), '11.222.333/0001-81');
  });

  test('WhatsApp', () {
    expect(toWhatsAppPhoneNumber('(11) 98765-4321'), '5511987654321');
    expect(toWhatsAppPhoneNumber('(11) 3456-7890'), '551134567890');
    expect(toWhatsAppPhoneNumber('+55 11 98765-4321'), '5511987654321');
    expect(toWhatsAppPhoneNumber('005511987654321'), '5511987654321');
    expect(toWhatsAppPhoneNumber('98765-4321'), isNull);
  });
}
