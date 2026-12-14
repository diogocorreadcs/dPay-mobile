import 'package:sqflite/sqflite.dart';

import '../models/pagamento.dart';
import '../models/recibo.dart';
import '../shared/money.dart';
import 'database.dart';
import 'empresa_repo.dart';
import 'licenca.dart';

// valor_pago nunca é gravado: sempre vem da soma dos pagamentos.
const _selectRecibos = '''
  SELECT * FROM (
    SELECT r.id, r.cliente_id, c.nome AS cliente_nome, c.cpf AS cliente_cpf,
           c.telefone AS cliente_telefone, c.endereco AS cliente_endereco,
           r.descricao, r.valor_total, r.criado_em, r.nota_fiscal_emitida,
           r.parcela_artigo, r.parcela_nome_aluno, r.parcela_mes, r.parcela_ano,
           r.status_assinatura, r.assinado_em, r.assinatura_cliente_path,
           r.empresa_assinou, r.empresa_assinada_em,
           COALESCE((SELECT SUM(p.valor) FROM recibo_pagamentos p WHERE p.recibo_id = r.id), 0)
             AS valor_pago
      FROM recibos r
      JOIN clientes c ON c.id = r.cliente_id
  )''';

/// Pagamento do extrato vindo do editor. [data] em 'YYYY-MM-DD'.
typedef PagamentoInput = ({String data, int valor, String forma});

final _formatoData = RegExp(r'^\d{4}-\d{2}-\d{2}$');

enum ParteAssinatura { empresa, cliente }

/// Prefixo do PNG desenhado pelo cliente em media/ (fora da limpeza de imagens do EmpresaRepo).
String prefixoAssinaturaCliente(int reciboId) => 'assinatura-cliente-$reciboId';

class RecibosRepo {
  RecibosRepo(this.db);
  final Database db;

  /// Todos os recibos, mais novos primeiro. Busca e filtros são feitos na tela, como no desktop.
  /// Mais novos primeiro; com [clienteId], só os recibos desse cliente (histórico da ficha).
  Future<List<Recibo>> listar({int? clienteId}) async {
    final rows = clienteId == null
        ? await db.rawQuery('$_selectRecibos ORDER BY criado_em DESC, id DESC')
        : await db.rawQuery('$_selectRecibos WHERE cliente_id = ? ORDER BY criado_em DESC, id DESC', [clienteId]);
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
    exigirLicencaAtiva();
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
        final atual = await txn.query(
          'recibos',
          columns: ['status_assinatura', 'empresa_assinou'],
          where: 'id = ?',
          whereArgs: [id],
        );
        if (atual.isEmpty) throw DpayErro('Este recibo não foi encontrado.');
        if (atual.first['status_assinatura'] == 'ASSINADO' || atual.first['empresa_assinou'] == 1) {
          throw DpayErro('Desmarque as assinaturas antes de alterar este recibo.');
        }
        await txn.update('recibos', valores, where: 'id = ?', whereArgs: [id]);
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

  /// Pagamento rápido (quitar com um toque, [valor] nulo) ou parcial direto no recibo, sem abrir o
  /// editor. Segue as regras do salvar(): recibo assinado não muda e o pago nunca passa do total.
  Future<void> registrarPagamento(int id, {int? valor, required String data, required String forma}) async {
    exigirLicencaAtiva();
    if ((valor != null && valor <= 0) || !formasPagamento.contains(forma) || !_dataValida(data)) {
      throw DpayErro('Confira a data, o valor e a forma de cada pagamento.');
    }
    await db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''SELECT r.valor_total, r.status_assinatura, r.empresa_assinou,
                  COALESCE((SELECT SUM(p.valor) FROM recibo_pagamentos p WHERE p.recibo_id = r.id), 0) AS pago
             FROM recibos r WHERE r.id = ?''',
        [id],
      );
      if (rows.isEmpty) throw DpayErro('Este recibo não foi encontrado.');
      final r = rows.first;
      if (r['status_assinatura'] == 'ASSINADO' || r['empresa_assinou'] == 1) {
        throw DpayErro('Desmarque as assinaturas antes de alterar este recibo.');
      }
      final saldo = (r['valor_total'] as int) - (r['pago'] as int);
      if (saldo <= 0) throw DpayErro('Este recibo já está quitado.');
      final pagar = valor ?? saldo;
      if (pagar > saldo) {
        throw DpayErro('O pagamento (${formatCurrency(pagar)}) passa do que falta (${formatCurrency(saldo)}).');
      }
      await txn.insert('recibo_pagamentos', {
        'recibo_id': id,
        'data_pagamento': data,
        'valor': pagar,
        'forma_pagamento': forma,
      });
    });
  }

  /// Marca ou desmarca a assinatura de uma das partes (setSignatureStatus do desktop). A data é a da
  /// primeira marcação. [imagemCliente] é o PNG desenhado pelo cliente (nome em media/, de
  /// EmpresaRepo.guardarImagem); desmarcar ou trocar o desenho apaga o arquivo anterior.
  Future<void> registrarAssinatura(int id, ParteAssinatura parte, bool assinado, {String? imagemCliente}) async {
    exigirLicencaAtiva();
    final midia = EmpresaRepo(db);
    if (imagemCliente != null &&
        (parte != ParteAssinatura.cliente || !assinado || midia.imagem(imagemCliente) == null)) {
      throw DpayErro('O estado da assinatura é inválido.');
    }
    final marcado = assinado ? 1 : 0;
    final anterior = await db.transaction((txn) async {
      final atual = await txn.query('recibos', columns: ['assinatura_cliente_path'], where: 'id = ?', whereArgs: [id]);
      if (atual.isEmpty) throw DpayErro('Este recibo não foi encontrado.');
      if (parte == ParteAssinatura.empresa) {
        await txn.rawUpdate(
          '''UPDATE recibos
                SET empresa_assinou = ?,
                    empresa_assinada_em = CASE WHEN ? = 1
                      THEN COALESCE(empresa_assinada_em, datetime('now', 'localtime')) ELSE NULL END
              WHERE id = ?''',
          [marcado, marcado, id],
        );
        return null;
      }
      await txn.rawUpdate(
        '''UPDATE recibos
              SET status_assinatura = CASE WHEN ? = 1 THEN 'ASSINADO' ELSE 'PENDENTE' END,
                  assinado_em = CASE WHEN ? = 1
                    THEN COALESCE(assinado_em, datetime('now', 'localtime')) ELSE NULL END,
                  assinatura_cliente_path = ?
            WHERE id = ?''',
        [marcado, marcado, imagemCliente, id],
      );
      return atual.first['assinatura_cliente_path'] as String?;
    });
    if (anterior != null && anterior != imagemCliente) await midia.imagem(anterior)?.delete();
  }
}

/// 'YYYY-MM-DD' que existe no calendário (recusa 2026-02-31).
bool _dataValida(String data) {
  if (!_formatoData.hasMatch(data)) return false;
  final d = DateTime.tryParse(data);
  return d != null && dataIso(d) == data;
}
