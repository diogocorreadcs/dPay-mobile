// Porta do src/shared/transportDescription.ts do dPay desktop.

const mesesParcela = [
  'Janeiro',
  'Fevereiro',
  'Março',
  'Abril',
  'Maio',
  'Junho',
  'Julho',
  'Agosto',
  'Setembro',
  'Outubro',
  'Novembro',
  'Dezembro',
];

/// "Transporte escolar do aluno Pedro, referente ao mês Março/2026." ou '' se faltar algo.
String createTransportDescription({
  required String artigo,
  required String nomeAluno,
  required int mes,
  required String ano,
}) {
  final nome = nomeAluno.trim();
  final anoNumero = int.tryParse(ano) ?? 0;
  if ((artigo != 'do' && artigo != 'da') ||
      nome.isEmpty ||
      mes < 1 ||
      mes > 12 ||
      !RegExp(r'^\d{4}$').hasMatch(ano) ||
      anoNumero < 1900) {
    return '';
  }
  final substantivo = artigo == 'do' ? 'aluno' : 'aluna';
  return 'Transporte escolar $artigo $substantivo $nome, referente ao mês ${mesesParcela[mes - 1]}/$ano.';
}

typedef ReferenciaTransporte = ({String artigo, String nomeAluno, int mes, int ano});

ReferenciaTransporte? parseTransportDescription(String descricao) {
  final m = RegExp(
    r'^Transporte escolar (do|da) (aluno|aluna) (.+), referente ao mês ([^/]+)/(\d{4})\.$',
    caseSensitive: false,
  ).firstMatch(descricao.trim());
  if (m == null) return null;
  final artigo = m[1]!.toLowerCase();
  final substantivo = m[2]!.toLowerCase();
  if ((artigo == 'do') != (substantivo == 'aluno')) return null;
  final nome = m[3]!.trim();
  final mes = mesesParcela.indexWhere((nomeMes) => _normalizar(nomeMes) == _normalizar(m[4]!)) + 1;
  final ano = int.parse(m[5]!);
  if (nome.isEmpty || nome.length > 200 || mes < 1 || ano < 1900) return null;
  return (artigo: artigo, nomeAluno: nome, mes: mes, ano: ano);
}

/// Mês seguinte da parcela (dezembro vira janeiro do ano seguinte).
(int mes, int ano) nextInstallment(int mes, int ano) {
  if (mes < 1 || mes > 12 || ano < 1900 || ano > 9999) {
    throw ArgumentError('A referência da parcela não é válida.');
  }
  if (mes == 12 && ano == 9999) throw ArgumentError('Não é possível avançar uma parcela além do ano 9999.');
  return mes == 12 ? (1, ano + 1) : (mes + 1, ano);
}

/// Troca o mês/ano de referência numa descrição existente (usado no "Repetir próximo mês").
String updateInstallmentDescription(String descricao, int mes, int ano) {
  final ref = parseTransportDescription(descricao);
  if (ref != null) {
    return createTransportDescription(artigo: ref.artigo, nomeAluno: ref.nomeAluno, mes: mes, ano: '$ano');
  }
  final padrao = RegExp(r'(referente ao mês\s+)([A-Za-zÀ-ÿ]+)/(\d{4})', caseSensitive: false);
  if (padrao.hasMatch(descricao)) {
    return descricao.replaceFirstMapped(padrao, (m) => '${m[1]}${mesesParcela[mes - 1]}/$ano');
  }
  final sufixo = 'Referente ao mês ${mesesParcela[mes - 1]}/$ano.';
  return descricao.trim().isEmpty ? sufixo : '${descricao.trim()}\n$sufixo';
}

/// DateTime -> "06 de Dezembro de 2026" (o "Criado em" do recibo no desktop).
String dataPorExtenso(DateTime d) => '${d.day.toString().padLeft(2, '0')} de ${mesesParcela[d.month - 1]} de ${d.year}';

/// Acentos do português e a letra sem acento (o Dart não tem normalize("NFD")).
const acentos = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ã': 'a',
  'é': 'e',
  'ê': 'e',
  'í': 'i',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ú': 'u',
  'ç': 'c',
};

// Sem NFD no Dart: basta cobrir os acentos do português (o desktop usa normalize("NFD")).
String _normalizar(String s) => s.toLowerCase().split('').map((c) => acentos[c] ?? c).join();
