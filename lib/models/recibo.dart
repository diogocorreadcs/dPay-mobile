import '../shared/transport_description.dart';

class Recibo {
  const Recibo({
    required this.id,
    required this.clienteId,
    required this.clienteNome,
    required this.clienteCpf,
    required this.clienteTelefone,
    required this.clienteEndereco,
    required this.descricao,
    required this.valorTotal,
    required this.valorPago,
    required this.criadoEm,
    required this.notaFiscal,
    required this.parcelaArtigo,
    required this.parcelaNomeAluno,
    required this.parcelaMes,
    required this.parcelaAno,
    required this.empresaAssinou,
    required this.empresaAssinadaEm,
    required this.clienteAssinou,
    required this.clienteAssinadoEm,
    required this.assinaturaCliente,
    this.recorrente = false,
  });

  final int id;
  final int clienteId;
  final String clienteNome;
  final String clienteCpf;
  final String clienteTelefone;
  final String clienteEndereco;
  final String descricao;
  final int valorTotal; // centavos
  final int valorPago; // centavos, SUM(recibo_pagamentos.valor)
  final String criadoEm; // ISO-8601 UTC
  final bool notaFiscal;
  // Parcela: nulos só em recibos criados antes da v2.
  final String? parcelaArtigo; // 'do' | 'da'
  final String? parcelaNomeAluno;
  final int? parcelaMes;
  final int? parcelaAno;
  // Assinaturas (v4). Datas em 'YYYY-MM-DD HH:MM:SS' local, como no desktop.
  final bool empresaAssinou;
  final String? empresaAssinadaEm;
  final bool clienteAssinou; // status_assinatura = 'ASSINADO'
  final String? clienteAssinadoEm;
  final String? assinaturaCliente; // nome do PNG desenhado em media/, se houver
  final bool recorrente; // v7: recibo mensal, entra em "Gerar recibos do mês"

  /// Com qualquer assinatura registrada o recibo não pode ser alterado.
  bool get bloqueado => empresaAssinou || clienteAssinou;

  int get saldo => valorTotal > valorPago ? valorTotal - valorPago : 0;
  bool get quitado => saldo == 0;
  bool get parcial => !quitado && valorPago > 0;

  /// Mês da parcela (ou do cadastro, nos recibos sem parcela) como ano * 12 + mês - 1, para comparar.
  int get competencia {
    if (parcelaMes != null && parcelaAno != null) return parcelaAno! * 12 + parcelaMes! - 1;
    final criado = DateTime.parse(criadoEm).toLocal();
    return criado.year * 12 + criado.month - 1;
  }

  /// Com saldo e de uma competência anterior ao mês de [hoje]. Não há data de vencimento: a regra é só o mês.
  bool atrasado(DateTime hoje) => !quitado && competencia < hoje.year * 12 + hoje.month - 1;

  /// "RECIBO 00001", como no desktop.
  String get codigo => 'RECIBO ${id.toString().padLeft(5, '0')}';

  /// "Março de 2026" ou null.
  String? get parcela =>
      parcelaMes == null || parcelaAno == null ? null : '${mesesParcela[parcelaMes! - 1]} de $parcelaAno';

  factory Recibo.fromMap(Map<String, Object?> m) => Recibo(
    id: m['id'] as int,
    clienteId: m['cliente_id'] as int,
    clienteNome: m['cliente_nome'] as String,
    clienteCpf: m['cliente_cpf'] as String,
    clienteTelefone: m['cliente_telefone'] as String,
    clienteEndereco: m['cliente_endereco'] as String,
    descricao: m['descricao'] as String,
    valorTotal: m['valor_total'] as int,
    valorPago: m['valor_pago'] as int,
    criadoEm: m['criado_em'] as String,
    notaFiscal: m['nota_fiscal_emitida'] == 1,
    parcelaArtigo: m['parcela_artigo'] as String?,
    parcelaNomeAluno: m['parcela_nome_aluno'] as String?,
    parcelaMes: m['parcela_mes'] as int?,
    parcelaAno: m['parcela_ano'] as int?,
    empresaAssinou: m['empresa_assinou'] == 1,
    empresaAssinadaEm: m['empresa_assinada_em'] as String?,
    clienteAssinou: m['status_assinatura'] == 'ASSINADO',
    clienteAssinadoEm: m['assinado_em'] as String?,
    assinaturaCliente: m['assinatura_cliente_path'] as String?,
    recorrente: m['recorrente'] == 1,
  );
}
