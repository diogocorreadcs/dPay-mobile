// Mesma lista do desktop (src/shared/types.ts) e do CHECK em recibo_pagamentos.
const formasPagamento = ['Pix', 'Dinheiro', 'Cheque', 'Cartão de Débito', 'Cartão de Crédito'];

class Pagamento {
  const Pagamento({
    required this.id,
    required this.reciboId,
    required this.dataPagamento,
    required this.valor,
    required this.formaPagamento,
    this.observacao = '',
  });

  final int id;
  final int reciboId;
  final String dataPagamento; // 'YYYY-MM-DD'
  final int valor; // centavos
  final String formaPagamento;
  final String observacao; // v7; vazia nos pagamentos antigos

  factory Pagamento.fromMap(Map<String, Object?> m) => Pagamento(
    id: m['id'] as int,
    reciboId: m['recibo_id'] as int,
    dataPagamento: m['data_pagamento'] as String,
    valor: m['valor'] as int,
    formaPagamento: m['forma_pagamento'] as String,
    observacao: m['observacao'] as String? ?? '',
  );
}
