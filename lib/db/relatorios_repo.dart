import 'package:sqflite/sqflite.dart';

import '../models/pagamento.dart';
import '../models/relatorio.dart';
import '../shared/transport_description.dart';
import 'database.dart';

/// Portes do annualTaxRepository e do customerReportRepository do desktop. Sem o "valor pago sem
/// extrato" do desktop: o pago é sempre a soma de recibo_pagamentos.
class RelatoriosRepo {
  RelatoriosRepo(this.db);
  final Database db;

  /// Todos os recibos com os seus pagamentos (uma consulta, agrupada aqui).
  Future<List<ReciboRelatorio>> _recibos() async {
    final rows = await db.rawQuery('''
      SELECT r.id, r.cliente_id, c.nome AS cliente_nome, c.cpf AS cliente_cpf, r.descricao, r.criado_em,
             r.valor_total, r.nota_fiscal_emitida, r.parcela_mes, r.parcela_ano,
             p.id AS pagamento_id, p.data_pagamento, p.valor AS pagamento_valor, p.forma_pagamento
        FROM recibos r
        JOIN clientes c ON c.id = r.cliente_id
        LEFT JOIN recibo_pagamentos p ON p.recibo_id = r.id
       ORDER BY r.id, p.data_pagamento, p.id''');
    final linhas = <int, Map<String, Object?>>{}; // primeira linha de cada recibo
    final pagamentos = <int, List<Pagamento>>{};
    for (final row in rows) {
      final id = row['id'] as int;
      linhas.putIfAbsent(id, () => row);
      final lista = pagamentos.putIfAbsent(id, () => []);
      if (row['pagamento_id'] != null) {
        lista.add(
          Pagamento(
            id: row['pagamento_id'] as int,
            reciboId: id,
            dataPagamento: row['data_pagamento'] as String,
            valor: row['pagamento_valor'] as int,
            formaPagamento: row['forma_pagamento'] as String,
          ),
        );
      }
    }
    return [for (final MapEntry(key: id, value: row) in linhas.entries) _recibo(row, pagamentos[id]!)];
  }

  /// Contratado e saldo pelo ano da parcela; recebido pela data do pagamento.
  Future<DemonstrativoIrpf> demonstrativoIrpf(int ano) async {
    if (ano < 1900 || ano > 9999) throw DpayErro('Selecione um ano-calendário válido.');
    final recibos = await _recibos();

    final anos = {DateTime.now().year, ano};
    for (final r in recibos) {
      anos.addAll([
        r.criadoEm.year,
        r.parcelaAno,
        for (final p in r.pagamentos) int.parse(p.dataPagamento.substring(0, 4)),
      ]);
    }
    final d = DemonstrativoIrpf(ano, anos.where((a) => a >= 1900 && a <= 9999).toList()..sort((a, b) => b - a));

    final clientes = <int, ClienteIrpf>{};
    for (final r in recibos) {
      final daParcela = r.parcelaAno == ano;
      final noAno = [
        for (final p in r.pagamentos)
          if (p.dataPagamento.startsWith('$ano-')) p,
      ];
      if (!daParcela && noAno.isEmpty) continue;

      final cliente = clientes.putIfAbsent(r.clienteId, () => ClienteIrpf(r.clienteId, r.clienteNome, r.clienteCpf));
      cliente.recibos.add(r.id);
      d.recibos++;
      if (daParcela) {
        d.contratado.somar(r.notaFiscal, r.valorTotal);
        cliente.contratado.somar(r.notaFiscal, r.valorTotal);
        d.pendente.somar(r.notaFiscal, r.falta);
        cliente.pendente.somar(r.notaFiscal, r.falta);
      }
      for (final p in noAno) {
        final mes = d.meses[int.parse(p.dataPagamento.substring(5, 7)) - 1];
        mes.recebido.somar(r.notaFiscal, p.valor);
        mes.pagamentos++;
        d.recebido.somar(r.notaFiscal, p.valor);
        cliente.recebido.somar(r.notaFiscal, p.valor);
        cliente.pagamentos++;
      }
    }
    d.clientes = clientes.values.toList()
      ..sort(
        (a, b) => b.recebido.total != a.recebido.total
            ? b.recebido.total - a.recebido.total
            : _ordemNome(a.nome, b.nome) != 0
            ? _ordemNome(a.nome, b.nome)
            : a.id - b.id,
      );
    return d;
  }

  /// Anos de parcela para o filtro do relatório por cliente (o atual sempre aparece).
  Future<List<int>> anosParcela() async {
    final anos = {DateTime.now().year, for (final r in await _recibos()) r.parcelaAno};
    return anos.toList()..sort((a, b) => b - a);
  }

  Future<RelatorioClientes> relatorioClientes(FiltrosRelatorio f) async {
    _validar(f);
    final temPeriodo = f.dataInicio != null || f.dataFim != null;
    bool noPeriodo(String data) =>
        (f.dataInicio == null || data.compareTo(f.dataInicio!) >= 0) &&
        (f.dataFim == null || data.compareTo(f.dataFim!) <= 0);

    // Base: ano da parcela, nota fiscal e clientes (também usada no calendário de 12 meses).
    final base = [
      for (final r in await _recibos())
        if (r.parcelaAno == f.anoParcela &&
            (f.notaFiscal == 'todas' || r.notaFiscal == (f.notaFiscal == 'com')) &&
            (f.clienteIds.isEmpty || f.clienteIds.contains(r.clienteId)))
          r,
    ];

    final filtrados = <ReciboRelatorio>[];
    for (final r in base) {
      final pagamentos = [
        for (final p in r.pagamentos)
          if (noPeriodo(p.dataPagamento) && (f.forma == 'Todas' || p.formaPagamento == f.forma)) p,
      ];
      final referencia = '${r.parcelaAno}-${r.parcelaMes.toString().padLeft(2, '0')}-01';
      // Recibo sem nenhum pagamento aparece com a forma "Todas" (e, havendo período, se a parcela cair nele).
      final semPagamento = f.forma == 'Todas' && r.pagamentos.isEmpty && (!temPeriodo || noPeriodo(referencia));
      if (pagamentos.isEmpty && !semPagamento) continue;
      if ((f.situacao == 'quitado' && r.falta > 0) || (f.situacao == 'pendente' && r.falta == 0)) continue;
      r.pagamentosFiltrados = pagamentos;
      filtrados.add(r);
    }
    filtrados.sort(_ordemReferencia);

    // Ranking pelo pago no período, para o "Limite X clientes".
    final pagos = <int, int>{};
    final nomes = <int, String>{};
    for (final r in filtrados) {
      pagos[r.clienteId] = (pagos[r.clienteId] ?? 0) + r.pagamentosFiltrados.fold(0, (s, p) => s + p.valor);
      nomes[r.clienteId] = r.clienteNome;
    }
    final ranking = pagos.keys.toList()
      ..sort(
        (a, b) => pagos[b]! != pagos[a]!
            ? pagos[b]! - pagos[a]!
            : _ordemNome(nomes[a]!, nomes[b]!) != 0
            ? _ordemNome(nomes[a]!, nomes[b]!)
            : a - b,
      );
    final incluidos = f.limiteClientes == null ? ranking : ranking.take(f.limiteClientes!).toList();
    final posicao = {for (final (i, id) in incluidos.indexed) id: i};
    final recibos = [
      for (final r in filtrados)
        if (posicao.containsKey(r.clienteId)) r,
    ];
    if (f.limiteClientes != null) {
      recibos.sort(
        (a, b) => posicao[a.clienteId]! != posicao[b.clienteId]!
            ? posicao[a.clienteId]! - posicao[b.clienteId]!
            : _ordemReferencia(a, b),
      );
    }

    final relatorio = RelatorioClientes(f);
    final grupos = <int, GrupoCliente>{};
    for (final r in recibos) {
      grupos.putIfAbsent(r.clienteId, () => GrupoCliente(r.clienteId, r.clienteNome, r.clienteCpf)).recibos.add(r);
      relatorio.contratado.somar(r.notaFiscal, r.valorTotal);
      relatorio.pagoNoPeriodo.somar(r.notaFiscal, r.pagamentosFiltrados.fold(0, (s, p) => s + p.valor));
      relatorio.emAberto.somar(r.notaFiscal, r.falta);
    }
    // Calendário: todos os recibos do ano do cliente; um mês com algum saldo fica pendente.
    for (final r in base) {
      final grupo = grupos[r.clienteId];
      if (grupo == null) continue;
      final atual = grupo.meses[r.parcelaMes - 1];
      grupo.meses[r.parcelaMes - 1] = atual == SituacaoMes.pendente || r.falta > 0
          ? SituacaoMes.pendente
          : SituacaoMes.quitado;
    }
    relatorio.grupos.addAll(grupos.values);
    return relatorio;
  }

  void _validar(FiltrosRelatorio f) {
    if (f.anoParcela < 1900 || f.anoParcela > 9999) throw DpayErro('Selecione um ano de parcela válido.');
    if (f.clienteIds.length > 500) throw DpayErro('A seleção de clientes é inválida ou excede o limite.');
    final limite = f.limiteClientes;
    if (limite != null && (limite < 1 || limite > 500)) {
      throw DpayErro('O limite deve ser um número inteiro entre 1 e 500.');
    }
    for (final (data, rotulo) in [(f.dataInicio, 'inicial'), (f.dataFim, 'final')]) {
      if (data != null && (DateTime.tryParse(data) == null || dataIso(DateTime.parse(data)) != data)) {
        throw DpayErro('A data $rotulo do relatório é inválida.');
      }
    }
    if (f.dataInicio != null && f.dataFim != null && f.dataInicio!.compareTo(f.dataFim!) > 0) {
      throw DpayErro('A data inicial não pode ser posterior à data final.');
    }
    if (f.forma != 'Todas' && !formasPagamento.contains(f.forma)) {
      throw DpayErro('A forma de pagamento selecionada é inválida.');
    }
    if (!situacoesRelatorio.containsKey(f.situacao)) throw DpayErro('A situação selecionada é inválida.');
    if (!notasFiscaisRelatorio.containsKey(f.notaFiscal)) {
      throw DpayErro('O filtro de nota fiscal selecionado é inválido.');
    }
  }
}

/// Ano e mês da parcela, data de emissão e id (compareReceiptReference do desktop).
int _ordemReferencia(ReciboRelatorio a, ReciboRelatorio b) {
  if (a.parcelaAno != b.parcelaAno) return a.parcelaAno - b.parcelaAno;
  if (a.parcelaMes != b.parcelaMes) return a.parcelaMes - b.parcelaMes;
  final porData = dataIso(a.criadoEm).compareTo(dataIso(b.criadoEm));
  return porData != 0 ? porData : a.id - b.id;
}

/// Ordem alfabética sem diferenciar acento nem maiúscula (o localeCompare pt-BR do desktop).
int _ordemNome(String a, String b) {
  String chave(String s) => s.toLowerCase().split('').map((c) => acentos[c] ?? c).join();
  return chave(a).compareTo(chave(b));
}

ReciboRelatorio _recibo(Map<String, Object?> row, List<Pagamento> pagamentos) {
  final criado = DateTime.parse(row['criado_em'] as String).toLocal(); // gravado em UTC
  return ReciboRelatorio(
    id: row['id'] as int,
    clienteId: row['cliente_id'] as int,
    clienteNome: row['cliente_nome'] as String,
    clienteCpf: row['cliente_cpf'] as String,
    descricao: row['descricao'] as String,
    criadoEm: criado,
    valorTotal: row['valor_total'] as int,
    notaFiscal: row['nota_fiscal_emitida'] == 1,
    parcelaMes: row['parcela_mes'] as int? ?? criado.month, // recibos de antes da v2
    parcelaAno: row['parcela_ano'] as int? ?? criado.year,
    pagamentos: List.unmodifiable(pagamentos),
  );
}
