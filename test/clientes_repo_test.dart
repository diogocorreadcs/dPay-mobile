import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  late Database db;
  late ClientesRepo clientes;
  late RecibosRepo recibos;

  setUp(() async {
    db = await bancoDeTeste();
    clientes = ClientesRepo(db);
    recibos = RecibosRepo(db);
  });

  tearDown(() => db.close());

  test('grava CPF e telefone só com dígitos e recusa dados inválidos', () async {
    await clientes.criar(nome: '  Ana  ', cpf: '529.982.247-25', telefone: '(11) 98765-4321');
    final ana = (await clientes.listar()).single;
    expect(ana.nome, 'Ana');
    expect(ana.cpf, '52998224725');
    expect(ana.telefone, '11987654321');

    await expectLater(clientes.criar(nome: ' '), throwsA(isA<DpayErro>()));
    await expectLater(clientes.criar(nome: 'B', cpf: '111.111.111-11'), throwsA(isA<DpayErro>()));
    await expectLater(clientes.criar(nome: 'B', telefone: '98765-4321'), throwsA(isA<DpayErro>()));
  });

  test('busca por nome, endereço, CPF e telefone', () async {
    await clientes.criar(nome: 'Ana Souza', cpf: '52998224725', endereco: 'Rua das Flores, 10');
    await clientes.criar(nome: 'Bruno', telefone: '(11) 3456-7890');

    Future<List<String>> nomes(String busca) async => [for (final c in await clientes.listar(busca)) c.nome];
    expect(await nomes(''), ['Ana Souza', 'Bruno']);
    expect(await nomes('souza'), ['Ana Souza']);
    expect(await nomes('flores'), ['Ana Souza']);
    expect(await nomes('529.982'), ['Ana Souza']);
    expect(await nomes('3456-78'), ['Bruno']);
    expect(await nomes('%'), isEmpty); // curinga escapado
  });

  test('resumo: recibos, pendentes e saldo em aberto vêm dos pagamentos', () async {
    final id = await clientes.criar(nome: 'Ana');
    await clientes.criar(nome: 'Bruno');
    await salvarRecibo(recibos, clienteId: id, pagamentos: [pagamento(30000)]); // quitado
    await salvarRecibo(recibos, clienteId: id, pagamentos: [pagamento(10000)]); // falta 200,00

    final [ana, bruno] = await clientes.listar();
    expect((ana.recibos, ana.recibosPendentes, ana.saldoEmAberto), (2, 1, 20000));
    expect((bruno.recibos, bruno.recibosPendentes, bruno.saldoEmAberto), (0, 0, 0));
  });

  test('atualizar', () async {
    final id = await clientes.criar(nome: 'Ana');
    await clientes.atualizar(id, nome: 'Ana Lima', telefone: '11987654321');
    final ana = (await clientes.listar()).single;
    expect((ana.nome, ana.telefone), ('Ana Lima', '11987654321'));
    await expectLater(clientes.atualizar(id, nome: ''), throwsA(isA<DpayErro>()));
    await expectLater(clientes.atualizar(999, nome: 'X'), throwsA(isA<DpayErro>()));
  });

  test('excluir só cliente sem recibos', () async {
    final semRecibo = await clientes.criar(nome: 'Ana');
    final comRecibo = await clientes.criar(nome: 'Bruno');
    await salvarRecibo(recibos, clienteId: comRecibo);

    await clientes.excluir(semRecibo);
    await expectLater(
      clientes.excluir(comRecibo),
      throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', contains('recibos vinculados'))),
    );
    await expectLater(clientes.excluir(999), throwsA(isA<DpayErro>()));
    expect([for (final c in await clientes.listar()) c.nome], ['Bruno']);
  });
}
