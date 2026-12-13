class Cliente {
  const Cliente({
    required this.id,
    required this.nome,
    required this.cpf,
    required this.telefone,
    required this.endereco,
    required this.createdAt,
    required this.updatedAt,
    required this.recibos,
    required this.recibosPendentes,
    required this.saldoEmAberto,
  });

  final int id;
  final String nome;
  final String cpf; // só dígitos
  final String telefone; // só dígitos
  final String endereco;
  final String createdAt; // ISO-8601 UTC
  final String updatedAt;
  final int recibos;
  final int recibosPendentes;
  final int saldoEmAberto; // centavos, soma de max(0, total - SUM(pagamentos))

  factory Cliente.fromMap(Map<String, Object?> m) => Cliente(
    id: m['id'] as int,
    nome: m['nome'] as String,
    cpf: m['cpf'] as String,
    telefone: m['telefone'] as String,
    endereco: m['endereco'] as String,
    createdAt: m['created_at'] as String,
    updatedAt: m['updated_at'] as String,
    recibos: m['recibos_count'] as int,
    recibosPendentes: m['recibos_pendentes_count'] as int,
    saldoEmAberto: m['saldo_em_aberto'] as int,
  );
}
