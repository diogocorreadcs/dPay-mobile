import '../db/database.dart';
import '../models/recibo.dart';
import 'money.dart';
import 'transport_description.dart';

/// Mensagem pronta da cobrança no WhatsApp; o usuário pode trocá-la em Configurações.
/// A linha %pix% some quando a empresa não tem dados de pagamento.
const modeloCobrancaPadrao = '''Olá, %primeiro_nome%! Tudo bem?
Segue o resumo da sua parcela referente a %competencia% (%recibo%):
Total: %total% · Pago: %pago% · Restante: %falta%
%pix%
Caso o pagamento já tenha sido realizado, desconsidere esta mensagem.
Atenciosamente,
%empresa%''';

/// Padrão da v1.1.x: quem nunca o alterou passa a usar o novo.
const modeloCobrancaV110 = '''Olá, %primeiro_nome%! Tudo bem?
Passando para lembrar, com todo o respeito, da parcela de %competencia% (%recibo%).
Total: %total% · Pago: %pago% · Falta: %falta%
Se o pagamento já foi feito, por favor desconsidere esta mensagem. Obrigado!
%empresa%''';

/// Variáveis aceitas no modelo, na ordem da ajuda: (nome, o que vira, exemplo).
const variaveisCobranca = [
  ('%cliente%', 'Nome completo do cliente', 'Marta Lima'),
  ('%primeiro_nome%', 'Primeiro nome do cliente', 'Marta'),
  ('%aluno%', 'Nome do aluno da parcela (vazio se não informado)', 'Lia'),
  ('%mes%', 'Mês da parcela (competência)', 'março'),
  ('%ano%', 'Ano da parcela', '2026'),
  ('%competencia%', 'Mês e ano da parcela', 'março de 2026'),
  ('%dia%', 'Dia de hoje', '13'),
  ('%data%', 'Data de hoje', '13/03/2026'),
  ('%total%', 'Valor total do recibo', 'R\$ 350,00'),
  ('%pago%', 'Quanto já foi pago', 'R\$ 150,00'),
  ('%falta%', 'Quanto falta pagar (em aberto)', 'R\$ 200,00'),
  ('%recibo%', 'Número do recibo', 'RECIBO 00012'),
  ('%descricao%', 'Descrição do serviço', 'Transporte escolar'),
  ('%empresa%', 'Nome da sua empresa (aba Empresa)', 'Van Escolar Sol'),
  ('%pix%', 'Dados de pagamento da aba Empresa (a linha some se estiver vazio)', 'Pix (CPF): 123.456.789-00'),
];

/// Troca as variáveis de [modelo] pelos dados do recibo. Variável desconhecida fica como está.
/// Recibo sem parcela (anterior à v2) usa o mês em que foi criado como competência.
String mensagemCobranca(String modelo, Recibo r, String empresa, {String pix = '', DateTime? hoje}) {
  hoje ??= DateTime.now();
  final criado = DateTime.parse(r.criadoEm).toLocal();
  final mes = mesesParcela[(r.parcelaMes ?? criado.month) - 1].toLowerCase();
  final ano = '${r.parcelaAno ?? criado.year}';
  final valores = {
    'cliente': r.clienteNome.trim(),
    'primeiro_nome': r.clienteNome.trim().split(RegExp(r'\s+')).first,
    'aluno': (r.parcelaNomeAluno ?? '').trim(),
    'mes': mes,
    'ano': ano,
    'competencia': '$mes de $ano',
    'dia': '${hoje.day}',
    'data': dataBr(dataIso(hoje)),
    'total': formatCurrency(r.valorTotal),
    'pago': formatCurrency(r.valorPago),
    'falta': formatCurrency(r.saldo),
    'recibo': r.codigo,
    'descricao': r.descricao.trim(),
    'empresa': empresa.trim(),
    'pix': pix.trim(),
  };
  String trocar(String linha) => linha.replaceAllMapped(
    RegExp(r'%([a-z_]+)%', caseSensitive: false),
    (m) => valores[m[1]!.toLowerCase()] ?? m[0]!,
  );
  // Variável vazia não deixa espaço duplo nem linha em branco sobrando; a linha que só tinha
  // variáveis vazias (como %pix% sem dados) sai inteira.
  return [
    for (final linha in modelo.split('\n'))
      if (linha.trim().isEmpty || trocar(linha).trim().isNotEmpty)
        trocar(linha).replaceAll(RegExp(r'[ \t]{2,}'), ' ').trimRight(),
  ].join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
