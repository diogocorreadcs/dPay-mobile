import 'package:sqflite/sqflite.dart';

import '../models/pagamento.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import 'database.dart';

// valor_pago nunca é gravado: sempre vem da soma dos pagamentos.
const _selectRecibos = '''
  SELECT * FROM (
    SELECT r.id, r.cliente_id, c.nome AS cliente_nome, c.cpf AS cliente_cpf,
           c.telefone AS cliente_telefone, c.endereco AS cliente_endereco,
           r.descricao, r.valor_total, r.criado_em, r.nota_fiscal_emitida,
           r.parcela_artigo, r.parcela_nome_aluno, r.parcela_mes, r.parcela_ano,
           COALESCE((SELECT SUM(p.valor) FROM recibo_pagamentos p WHERE p.recibo_id = r.id), 0)
             AS valor_pago
      FROM recibos r
      JOIN clientes c ON c.id = r.cliente_id
  )''';

/// Pagamento do extrato vindo do editor. [data] em 'YYYY-MM-DD'.
typedef PagamentoInput = ({String data, int valor, String forma});

final _formatoData = RegExp(r'^\d{4}-\d{2}-\d{2}$');

class RecibosRepo {
  RecibosRepo(this.db);
  final Database db;

  /// Todos os recibos, mais novos primeiro. Busca e filtros são feitos na tela, como no desktop.
  Future<List<Recibo>> listar() async {
    final rows = await db.rawQuery('$_selectRecibos ORDER BY criado_em DESC, id DESC');
    return rows.map(Recibo.fromMap).toList();
  }

  Future<Recibo?> buscar(int id) async {
    final rows = await db.rawQuery('$_selectRecibos WHERE id = ?', [id]);
    return rows.isEmpty ? null : Recibo.fromMap(rows.first);
  }

  Future<List<Pagamento>> pagamentos(int reciboId) async {
    final rows = await db.query(
      'recibo_pagamentos',
      where: 'recibo_id = ?',
      whereArgs: [reciboId],
      orderBy: 'data_pagamento, id',
    );
    return rows.map(Pagamento.fromMap).toList();
  }

  /// Cria ([id] nulo) ou altera um recibo e substitui o extrato inteiro numa única transação,
  /// como o save() do desktop. Recusa extrato cuja soma passe do valor total.
  Future<int> salvar({
    int? id,
    required int clienteId,
    required String descricao,
    required int valorTotal,
    required bool notaFiscal,
    required String parcelaArtigo,
    required String parcelaNomeAluno,
    required int parcelaMes,
    required int parcelaAno,
    required List<PagamentoInput> pagamentos,
  }) async {
    final texto = descricao.trim();
    if (texto.isEmpty) throw DpayErro('A descrição do serviço é obrigatória.');
    if (texto.length > 4000) throw DpayErro('A descrição deve ter até 4.000 caracteres.');
    if (valorTotal <= 0) throw DpayErro('O valor total precisa ser maior que zero.');
    if ((parcelaArtigo != 'do' && parcelaArtigo != 'da') ||
        parcelaNomeAluno.trim().length > 200 ||
        parcelaMes < 1 ||
        parcelaMes > 12 ||
        parcelaAno < 1900 ||
        parcelaAno > 9999) {
      throw DpayErro('Confira a referência da parcela, incluindo mês e ano.');
    }
    for (final p in pagamentos) {
      if (p.valor <= 0 || !formasPagamento.contains(p.forma) || !_dataValida(p.data)) {
        throw DpayErro('Confira a data, o valor e a forma de cada pagamento.');
      }
    }
    final soma = pagamentos.fold(0, (total, p) => total + p.valor);
    if (soma > valorTotal) {
      throw DpayErro(
        'A soma dos pagamentos (${formatCurrency(soma)}) passa do valor total (${formatCurrency(valorTotal)}).',
      );
    }

    final valores = {
      'cliente_id': clienteId,
      'descricao': texto,
      'valor_total': valorTotal,
      'nota_fiscal_emitida': notaFiscal ? 1 : 0,
      'parcela_artigo': parcelaArtigo,
      'parcela_nome_aluno': parcelaNomeAluno.trim(),
      'parcela_mes': parcelaMes,
      'parcela_ano': parcelaAno,
    };

    return db.transaction((txn) async {
      final cliente = await txn.query('clientes', columns: ['id'], where: 'id = ?', whereArgs: [clienteId]);
      if (cliente.isEmpty) throw DpayErro('O cliente selecionado não foi encontrado.');

      final int reciboId;
      if (id == null) {
        reciboId = await txn.insert('recibos', {...valores, 'criado_em': agoraIso()});
      } else {
        final alterados = await txn.update('recibos', valores, where: 'id = ?', whereArgs: [id]);
        if (alterados == 0) throw DpayErro('Este recibo não foi encontrado.');
        await txn.delete('recibo_pagamentos', where: 'recibo_id = ?', whereArgs: [id]);
        reciboId = id;
      }
      for (final p in pagamentos) {
        await txn.insert('recibo_pagamentos', {
          'recibo_id': reciboId,
          'data_pagamento': p.data,
          'valor': p.valor,
          'forma_pagamento': p.forma,
        });
      }
      return reciboId;
    });
  }
}

/// 'YYYY-MM-DD' que existe no calendário (recusa 2026-02-31).
bool _dataValida(String data) {
  if (!_formatoData.hasMatch(data)) return false;
  final d = DateTime.tryParse(data);
  return d != null && dataIso(d) == data;
}
