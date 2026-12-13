import '../models/recibo.dart';
import 'money.dart';
import 'transport_description.dart';
import 'validation.dart';

/// Link `https://wa.me/55DDDNUMERO` (com a mensagem, se houver). Nulo sem telefone válido com DDD.
Uri? linkWhatsApp(String telefone, [String? mensagem]) {
  final numero = toWhatsAppPhoneNumber(telefone);
  if (numero == null) return null;
  // encodeComponent (espaço vira %20): o "+" do queryParameters aparece literal em algumas versões do WhatsApp.
  final texto = mensagem == null || mensagem.isEmpty ? '' : '?text=${Uri.encodeComponent(mensagem)}';
  return Uri.parse('https://wa.me/$numero$texto');
}

/// Resumo do recibo para mandar ao cliente.
String mensagemReciboWhatsApp(Recibo r, String empresa) {
  final primeiroNome = r.clienteNome.trim().split(RegExp(r'\s+')).first;
  final aluno = (r.parcelaNomeAluno ?? '').trim();
  final parcela = r.parcelaMes == null || r.parcelaAno == null
      ? null
      : 'Parcela: ${mesesParcela[r.parcelaMes! - 1]} de ${r.parcelaAno}';
  return [
    'Olá, $primeiroNome! Segue o resumo do ${r.codigo}:',
    [if (aluno.isNotEmpty) 'Aluno: $aluno', ?parcela].join(' · '),
    'Total: ${formatCurrency(r.valorTotal)} · Pago: ${formatCurrency(r.valorPago)} · Falta: ${formatCurrency(r.saldo)}',
    if (empresa.trim().isNotEmpty) empresa.trim(),
  ].where((l) => l.isNotEmpty).join('\n');
}
