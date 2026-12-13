import 'package:sqflite/sqflite.dart';

import '../models/cliente.dart';
import '../shared/validation.dart';
import 'database.dart';
import 'licenca.dart';

const _selectClientes = '''
  SELECT c.*,
         COUNT(r.id) AS recibos_count,
         COALESCE(SUM(CASE WHEN r.valor_total > COALESCE(p.pago, 0) THEN 1 ELSE 0 END), 0)
           AS recibos_pendentes_count,
         COALESCE(SUM(MAX(r.valor_total - COALESCE(p.pago, 0), 0)), 0) AS saldo_em_aberto
    FROM clientes c
    LEFT JOIN recibos r ON r.cliente_id = c.id
    LEFT JOIN (SELECT recibo_id, SUM(valor) AS pago FROM recibo_pagamentos GROUP BY recibo_id) p
           ON p.recibo_id = r.id''';

/// '%texto%' com %, _ e \ escapados (usar com ESCAPE '\').
String _like(String s) => '%${s.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%';

class ClientesRepo {
  ClientesRepo(this.db);
  final Database db;

  /// Busca por nome, endereço, CPF ou telefone (CPF e telefone comparados só pelos dígitos).
  Future<List<Cliente>> listar([String busca = '']) async {
    final texto = busca.trim();
    final digitos = digitsOnly(texto);
    final rows = await db.rawQuery(
      '''$_selectClientes
       WHERE ? = '' OR c.nome LIKE ? ESCAPE '\\' OR c.endereco LIKE ? ESCAPE '\\'
          OR (? <> '' AND (c.cpf LIKE ? OR c.telefone LIKE ?))
       GROUP BY c.id
       ORDER BY c.nome COLLATE NOCASE, c.id''',
      [texto, _like(texto), _like(texto), digitos, '%$digitos%', '%$digitos%'],
    );
    return rows.map(Cliente.fromMap).toList();
  }

  Future<int> criar({required String nome, String cpf = '', String telefone = '', String endereco = ''}) async {
    exigirLicencaAtiva();
    final valores = _validar(nome, cpf, telefone, endereco);
    final agora = agoraIso();
    return db.insert('clientes', {...valores, 'created_at': agora, 'updated_at': agora});
  }

  Future<void> atualizar(
    int id, {
    required String nome,
    String cpf = '',
    String telefone = '',
    String endereco = '',
  }) async {
    exigirLicencaAtiva();
    final valores = _validar(nome, cpf, telefone, endereco);
    final alterados = await db.update(
      'clientes',
      {...valores, 'updated_at': agoraIso()},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (alterados == 0) throw DpayErro('Este cliente não foi encontrado.');
  }

  /// Só exclui cliente sem recibos: o histórico financeiro é preservado.
  Future<void> excluir(int id) async {
    exigirLicencaAtiva();
    await _excluir(id);
  }

  Future<void> _excluir(int id) => db.transaction((txn) async {
    final vinculados = Sqflite.firstIntValue(
      await txn.rawQuery('SELECT COUNT(*) FROM recibos WHERE cliente_id = ?', [id]),
    );
    if ((vinculados ?? 0) > 0) {
      throw DpayErro(
        'Este cliente tem recibos vinculados. O histórico será preservado e o cliente não pode ser excluído.',
      );
    }
    final apagados = await txn.delete('clientes', where: 'id = ?', whereArgs: [id]);
    if (apagados == 0) throw DpayErro('Este cliente não foi encontrado.');
  });

  Map<String, Object?> _validar(String nome, String cpf, String telefone, String endereco) {
    if (nome.trim().isEmpty) throw DpayErro('O nome do cliente é obrigatório.');
    final cpfDigitos = digitsOnly(cpf);
    if (cpfDigitos.isNotEmpty && !isValidCpf(cpfDigitos)) throw DpayErro('Informe um CPF válido.');
    final telefoneDigitos = digitsOnly(telefone);
    if (telefoneDigitos.isNotEmpty && telefoneDigitos.length != 10 && telefoneDigitos.length != 11) {
      throw DpayErro('Informe o telefone com DDD.');
    }
    return {'nome': nome.trim(), 'cpf': cpfDigitos, 'telefone': telefoneDigitos, 'endereco': endereco.trim()};
  }
}
