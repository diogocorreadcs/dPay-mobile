import 'dart:io';

import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  late Database db;
  late RecibosRepo recibos;
  late int clienteId;

  setUp(() async {
    db = await bancoDeTeste();
    recibos = RecibosRepo(db);
    clienteId = await ClientesRepo(db).criar(nome: 'Maria', telefone: '11987654321');
  });

  tearDown(() => db.close());

  test('cria com parcela, NF e extrato; valorPago e saldo vêm da soma', () async {
    final id = await salvarRecibo(
      recibos,
      clienteId: clienteId,
      notaFiscal: true,
      artigo: 'da',
      aluno: ' Ana ',
      pagamentos: [
        pagamento(10000),
        pagamento(5000, data: '2026-03-01', forma: 'Dinheiro'),
      ],
    );
    final r = (await recibos.buscar(id))!;
    expect((r.valorPago, r.saldo, r.quitado), (15000, 15000, false));
    expect((r.notaFiscal, r.parcelaArtigo, r.parcelaNomeAluno, r.parcela), (true, 'da', 'Ana', 'Março de 2026'));
    expect((r.clienteNome, r.clienteTelefone), ('Maria', '11987654321'));
    expect(r.codigo, 'RECIBO ${id.toString().padLeft(5, '0')}');
    final extrato = await recibos.pagamentos(id);
    expect([for (final p in extrato) p.dataPagamento], ['2026-03-01', '2026-03-05']); // ordem por data
  });

  test('editar substitui o extrato inteiro', () async {
    final id = await salvarRecibo(recibos, clienteId: clienteId, pagamentos: [pagamento(10000), pagamento(5000)]);
    await salvarRecibo(
      recibos,
      id: id,
      clienteId: clienteId,
      descricao: 'Novo texto',
      total: 20000,
      pagamentos: [pagamento(20000)],
    );
    final r = (await recibos.buscar(id))!;
    expect((r.descricao, r.valorTotal, r.valorPago, r.quitado), ('Novo texto', 20000, 20000, true));
    expect((await recibos.pagamentos(id)).length, 1);
  });

  test('recusa extrato acima do total e não grava nada', () async {
    final id = await salvarRecibo(recibos, clienteId: clienteId, pagamentos: [pagamento(10000)]);
    await expectLater(
      salvarRecibo(recibos, id: id, clienteId: clienteId, pagamentos: [pagamento(20000), pagamento(10001)]),
      throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', contains('passa do valor total'))),
    );
    expect((await recibos.pagamentos(id)).single.valor, 10000);
  });

  test('validações com as mensagens do desktop', () async {
    Future<void> recusa(Future<int> f, String trecho) =>
        expectLater(f, throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', contains(trecho))));

    await recusa(salvarRecibo(recibos, clienteId: clienteId, descricao: ' '), 'descrição do serviço');
    await recusa(salvarRecibo(recibos, clienteId: clienteId, descricao: 'x' * 4001), '4.000');
    await recusa(salvarRecibo(recibos, clienteId: clienteId, total: 0), 'maior que zero');
    await recusa(salvarRecibo(recibos, clienteId: clienteId, mes: 13), 'referência da parcela');
    await recusa(salvarRecibo(recibos, clienteId: clienteId, ano: 99), 'referência da parcela');
    await recusa(salvarRecibo(recibos, clienteId: clienteId, artigo: 'de'), 'referência da parcela');
    await recusa(salvarRecibo(recibos, clienteId: clienteId, pagamentos: [pagamento(0)]), 'cada pagamento');
    await recusa(
      salvarRecibo(
        recibos,
        clienteId: clienteId,
        pagamentos: [pagamento(100, forma: 'Boleto')],
      ),
      'cada pagamento',
    );
    await recusa(
      salvarRecibo(
        recibos,
        clienteId: clienteId,
        pagamentos: [pagamento(100, data: '2026-02-31')],
      ),
      'cada pagamento',
    );
    await recusa(salvarRecibo(recibos, clienteId: 999), 'cliente selecionado');
    await recusa(salvarRecibo(recibos, id: 999, clienteId: clienteId), 'não foi encontrado');
    expect(await recibos.listar(), isEmpty);
  });

  test('listar traz os mais novos primeiro', () async {
    final primeiro = await salvarRecibo(recibos, clienteId: clienteId);
    final segundo = await salvarRecibo(recibos, clienteId: clienteId);
    expect([for (final r in await recibos.listar()) r.id], [segundo, primeiro]);
  });

  test('foreign keys ligadas: não apaga cliente com recibo', () async {
    await salvarRecibo(recibos, clienteId: clienteId);
    await expectLater(db.delete('clientes'), throwsA(isA<DatabaseException>()));
  });

  test('migração v1 -> v2 preserva os dados e deixa a parcela nula', () async {
    final pasta = await Directory.systemTemp.createTemp('dpay_migracao');
    final caminho = p.join(pasta.path, 'dpay.db');
    try {
      final v1 = await abrirBanco(caminho, 1);
      final cliente = await v1.insert('clientes', {'nome': 'Ana', 'created_at': 'x', 'updated_at': 'x'});
      final recibo = await v1.insert('recibos', {
        'cliente_id': cliente,
        'descricao': 'Antigo',
        'valor_total': 5000,
        'criado_em': '2026-01-01T00:00:00Z',
      });
      await v1.insert('recibo_pagamentos', {
        'recibo_id': recibo,
        'data_pagamento': '2026-01-02',
        'valor': 5000,
        'forma_pagamento': 'Pix',
      });
      await v1.close();

      final atual = await abrirBanco(caminho); // v1 -> atual, passando pela v2
      final r = (await RecibosRepo(atual).buscar(recibo))!;
      expect((r.descricao, r.valorPago, r.quitado, r.notaFiscal), ('Antigo', 5000, true, false));
      expect((r.parcelaArtigo, r.parcelaMes, r.parcelaAno, r.parcela), (null, null, null, null));
      expect(await atual.getVersion(), versaoDoBanco);
      await atual.close();
    } finally {
      await pasta.delete(recursive: true);
    }
  });
}
