class Empresa {
  const Empresa({
    required this.nomeFantasia,
    required this.razaoSocial,
    required this.cnpj,
    required this.telefone,
    required this.logo,
    required this.assinatura,
    this.pix = '',
  });

  final String nomeFantasia;
  final String razaoSocial;
  final String cnpj; // só dígitos
  final String telefone; // só dígitos
  final String? logo; // nome do arquivo em media/
  final String? assinatura; // nome do arquivo em media/
  final String pix; // v7: chave Pix ou dados de pagamento, para a variável %pix% da cobrança

  /// Nome mostrado no recibo, como no desktop.
  String get nomeExibicao => nomeFantasia.isNotEmpty
      ? nomeFantasia
      : razaoSocial.isNotEmpty
      ? razaoSocial
      : 'Empresa';

  factory Empresa.fromMap(Map<String, Object?> m) => Empresa(
    nomeFantasia: m['nome_fantasia'] as String,
    razaoSocial: m['razao_social'] as String,
    cnpj: m['cnpj'] as String,
    telefone: m['telefone'] as String,
    logo: m['logo_path'] as String?,
    assinatura: m['assinatura_empresa_path'] as String?,
    pix: m['pix'] as String? ?? '',
  );
}
