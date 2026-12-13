// Porta do src/shared/validation.ts do dPay desktop.

final _naoDigito = RegExp(r'\D');

String digitsOnly(String value) => value.replaceAll(_naoDigito, '');

/// "(11) 98765-4321" -> "5511987654321"; null se não for um número brasileiro com DDD.
String? toWhatsAppPhoneNumber(String value) {
  var digits = digitsOnly(value);
  if (digits.startsWith('00')) digits = digits.substring(2);
  if (RegExp(r'^55\d{10,11}$').hasMatch(digits)) return digits;
  if (RegExp(r'^\d{10,11}$').hasMatch(digits)) return '55$digits';
  return null;
}

String _troca(String s, String re, String Function(Match m) f) => s.replaceFirstMapped(RegExp(re), f);

String maskCnpj(String value) {
  var s = digitsOnly(value);
  if (s.length > 14) s = s.substring(0, 14);
  s = _troca(s, r'^(\d{2})(\d)', (m) => '${m[1]}.${m[2]}');
  s = _troca(s, r'^(\d{2})\.(\d{3})(\d)', (m) => '${m[1]}.${m[2]}.${m[3]}');
  s = _troca(s, r'\.(\d{3})(\d)', (m) => '.${m[1]}/${m[2]}');
  return _troca(s, r'(\d{4})(\d)', (m) => '${m[1]}-${m[2]}');
}

String maskCpf(String value) {
  var s = digitsOnly(value);
  if (s.length > 11) s = s.substring(0, 11);
  s = _troca(s, r'^(\d{3})(\d)', (m) => '${m[1]}.${m[2]}');
  s = _troca(s, r'^(\d{3})\.(\d{3})(\d)', (m) => '${m[1]}.${m[2]}.${m[3]}');
  return _troca(s, r'\.(\d{3})(\d)', (m) => '.${m[1]}-${m[2]}');
}

String maskPhone(String value) {
  var d = digitsOnly(value);
  if (d.length > 11) d = d.substring(0, 11);
  if (d.length <= 2) return d.isEmpty ? '' : '($d';
  if (d.length <= 6) return '(${d.substring(0, 2)}) ${d.substring(2)}';
  if (d.length <= 10) return '(${d.substring(0, 2)}) ${d.substring(2, 6)}-${d.substring(6)}';
  return '(${d.substring(0, 2)}) ${d.substring(2, 7)}-${d.substring(7)}';
}

bool _todosIguais(String s) => s.split('').every((c) => c == s[0]);

bool isValidCpf(String value) {
  final cpf = digitsOnly(value);
  if (cpf.length != 11 || _todosIguais(cpf)) return false;
  int digito(String base, int pesoInicial) {
    var soma = 0;
    for (var i = 0; i < base.length; i++) {
      soma += int.parse(base[i]) * (pesoInicial - i);
    }
    final resto = (soma * 10) % 11;
    return resto == 10 ? 0 : resto;
  }

  return cpf.endsWith('${digito(cpf.substring(0, 9), 10)}${digito(cpf.substring(0, 10), 11)}');
}

bool isValidCnpj(String value) {
  final cnpj = digitsOnly(value);
  if (cnpj.length != 14 || _todosIguais(cnpj)) return false;
  int digito(String base, List<int> pesos) {
    var soma = 0;
    for (var i = 0; i < base.length; i++) {
      soma += int.parse(base[i]) * pesos[i];
    }
    final resto = soma % 11;
    return resto < 2 ? 0 : 11 - resto;
  }

  final base = cnpj.substring(0, 12);
  final primeiro = digito(base, [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]);
  final segundo = digito('$base$primeiro', [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]);
  return cnpj.endsWith('$primeiro$segundo');
}
