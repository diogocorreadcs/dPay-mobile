import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/db/relatorios_repo.dart';
import 'package:dpay_mobile/models/relatorio.dart';
import 'package:dpay_mobile/shared/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

Matcher erro(String mensagem) => throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', mensagem));

void main() {
  late Database db;
  late RelatoriosRepo relatorios;
  late int ana;
  late int bia;
  late int r1; // Ana, parcela 12/2026, com NF, R$ 300; pagos 05/12/2026 (Pix) e 10/01/2027 (Dinheiro)
  late int r2; // Bia, parcela 03/2027, sem NF, R$ 200; quitado em 05/03/2027
  late int r3; // Ana, parcela 05/2027, com NF, R$ 100; sem pagamentos

  setUp(() async {
    db = await bancoDeTeste();
    addTearDown(db.close);
    relatorios = RelatoriosRepo(db);
    final clientes = ClientesRepo(db);
    final recibos = RecibosRepo(db);
    ana = await clientes.criar(nome: 'Ana', cpf: '52998224725');
    bia = await clientes.criar(nome: 'Bia');
    r1 = await salvarRecibo(
      recibos,
      clienteId: ana,
      total: 30000,
      notaFiscal: true,
      mes: 12,
      ano: 2026,
      pagamentos: [
        pagamento(10000, data: '2026-12-05'),
        pagamento(5000, data: '2027-01-10', forma: 'Dinheiro'),
      ],
    );
    r2 = await salvarRecibo(
      recibos,
      clienteId: bia,
      total: 20000,
      mes: 3,
      ano: 2027,
      pagamentos: [pagamento(20000, data: '2027-03-05')],
    );
    r3 = await salvarRecibo(recibos, clienteId: ana, total: 10000, notaFiscal: true, mes: 5, ano: 2027);
  });

  group('demonstrativo IRPF', () {
    test('contratado e saldo pelo ano da parcela; recebido pela data do pagamento', () async {
      final d = await relatorios.demonstrativoIrpf(2027);
      expect((d.contratado.comNf, d.contratado.semNf), (10000, 20000));
      expect((d.recebido.comNf, d.recebido.semNf), (5000, 20000)); // o pagamento de janeiro da parcela de 2026 conta
      expect((d.pendente.comNf, d.pendente.semNf), (10000, 0));
      expect(d.recibos, 3);
      expect((d.meses[0].recebido.comNf, d.meses[0].pagamentos), (5000, 1));
      expect((d.meses[2].recebido.semNf, d.meses[2].pagamentos), (20000, 1));
      expect(d.meses.where((m) => m.pagamentos > 0).length, 2);

      expect([for (final c in d.clientes) c.nome], ['Bia', 'Ana']); // maior recebido primeiro
      final a = d.clientes.last;
      expect((a.recebido.comNf, a.contratado.comNf, a.recibos.length, a.pagamentos), (5000, 10000, 2, 1));

      final d2026 = await relatorios.demonstrativoIrpf(2026);
      expect((d2026.contratado.comNf, d2026.recebido.comNf, d2026.pendente.comNf), (30000, 10000, 15000));
      expect(d2026.meses[11].recebido.comNf, 10000);
      expect(d2026.anosDisponiveis.take(2), containsAll([2027, 2026]));
      expect(d2026.anosDisponiveis, contains(DateTime.now().year));
      expect(d2026.anosDisponiveis, orderedEquals([...d2026.anosDisponiveis]..sort((a, b) => b - a)));
    });

    test('ano sem lançamentos e ano inválido', () async {
      final vazio = await relatorios.demonstrativoIrpf(2030);
      expect((vazio.contratado.total, vazio.recebido.total, vazio.recibos), (0, 0, 0));
      expect(vazio.clientes, isEmpty);
      expect(vazio.meses.length, 12);
      expect(vazio.anosDisponiveis, contains(2030));
      await expectLater(relatorios.demonstrativoIrpf(1800), erro('Selecione um ano-calendário válido.'));
    });

    test('recibo sem parcela (antes da v2) usa o mês e o ano da emissão', () async {
      await db.insert('recibos', {
        'cliente_id': bia,
        'descricao': 'Antigo',
        'valor_total': 5000,
        'criado_em': '2025-06-15T12:00:00Z',
      });
      expect((await relatorios.demonstrativoIrpf(2025)).contratado.semNf, 5000);
      expect(await relatorios.anosParcela(), contains(2025));
      final r = await relatorios.relatorioClientes(const FiltrosRelatorio(anoParcela: 2025));
      expect(r.grupos.single.recibos.single.parcelaMes, 6);
      expect(r.grupos.single.meses[5], SituacaoMes.pendente);
    });

    test('resumo para copiar', () async {
      final texto = (await relatorios.demonstrativoIrpf(2027)).resumo;
      expect(texto, contains('Ano-calendário: 2027'));
      expect(texto, contains('Total recebido no ano: ${formatCurrency(25000)}'));
      expect(
        texto,
        contains(
          'Jan — com NF ${formatCurrency(5000)} | sem NF ${formatCurrency(0)} | total ${formatCurrency(5000)} (1 pagamentos)',
        ),
      );
      expect(texto, contains('Ana — CPF 529.982.247-25'));
      expect(texto, contains('Bia — CPF não informado'));
    });
  });

  group('relatório por cliente', () {
    Future<RelatorioClientes> rel(FiltrosRelatorio f) => relatorios.relatorioClientes(f);
    List<int> ids(RelatorioClientes r) => [
      for (final g in r.grupos)
        for (final x in g.recibos) x.id,
    ];

    test('ano da parcela: totais com e sem NF, grupos e calendário', () async {
      final r = await rel(const FiltrosRelatorio(anoParcela: 2027));
      expect(ids(r), [r2, r3]);
      expect([for (final g in r.grupos) g.nome], ['Bia', 'Ana']);
      expect((r.contratado.comNf, r.contratado.semNf), (10000, 20000));
      expect((r.pagoNoPeriodo.comNf, r.pagoNoPeriodo.semNf), (0, 20000));
      expect((r.emAberto.comNf, r.emAberto.semNf), (10000, 0));
      expect(r.grupos.first.meses[2], SituacaoMes.quitado);
      expect(r.grupos.last.meses[4], SituacaoMes.pendente);
      expect(r.grupos.last.meses[0], SituacaoMes.semRecibo);
    });

    test('forma e período filtram os pagamentos; recibo sem pagamento só se a parcela cair no período', () async {
      final pix = await rel(const FiltrosRelatorio(anoParcela: 2026, forma: 'Pix'));
      expect(pix.grupos.single.recibos.single.pagamentosFiltrados.single.valor, 10000);
      expect(pix.pagoNoPeriodo.total, 10000);

      final janeiro = await rel(const FiltrosRelatorio(anoParcela: 2026, dataInicio: '2027-01-01'));
      expect(janeiro.pagoNoPeriodo.total, 5000);

      expect(
        ids(await rel(const FiltrosRelatorio(anoParcela: 2027, dataInicio: '2027-06-01', dataFim: '2027-06-30'))),
        isEmpty,
      );
      expect(
        ids(await rel(const FiltrosRelatorio(anoParcela: 2027, dataInicio: '2027-05-01', dataFim: '2027-05-31'))),
        [r3],
      );
      expect(ids(await rel(const FiltrosRelatorio(anoParcela: 2027, forma: 'Pix'))), [r2]); // r3 sem pagamento sai
    });

    test('situação, nota fiscal, clientes e limite', () async {
      expect(ids(await rel(const FiltrosRelatorio(anoParcela: 2027, situacao: 'pendente'))), [r3]);
      expect(ids(await rel(const FiltrosRelatorio(anoParcela: 2027, situacao: 'quitado'))), [r2]);
      expect(ids(await rel(const FiltrosRelatorio(anoParcela: 2027, notaFiscal: 'com'))), [r3]);
      expect(ids(await rel(FiltrosRelatorio(anoParcela: 2027, clienteIds: {ana}))), [r3]);
      expect(ids(await rel(const FiltrosRelatorio(anoParcela: 2027, limite: 1))), [r2]); // Bia pagou mais
      expect(r1, isNot(r2));
    });

    test('validações com as mensagens do desktop', () async {
      await expectLater(
        rel(const FiltrosRelatorio(anoParcela: 2027, limite: 0)),
        erro('O limite deve ser um número inteiro entre 1 e 500.'),
      );
      await expectLater(
        rel(const FiltrosRelatorio(anoParcela: 2027, dataInicio: '2027-02-01', dataFim: '2027-01-01')),
        erro('A data inicial não pode ser posterior à data final.'),
      );
      await expectLater(
        rel(const FiltrosRelatorio(anoParcela: 2027, dataFim: '2027-02-30')),
        erro('A data final do relatório é inválida.'),
      );
      await expectLater(
        rel(const FiltrosRelatorio(anoParcela: 2027, forma: 'Boleto')),
        erro('A forma de pagamento selecionada é inválida.'),
      );
      await expectLater(rel(const FiltrosRelatorio(anoParcela: 1800)), erro('Selecione um ano de parcela válido.'));
    });

    test('filtros ativos para o botão "Filtros (n)"', () {
      expect(const FiltrosRelatorio(anoParcela: 2027).ativos, 0);
      expect(const FiltrosRelatorio(anoParcela: 2027, forma: 'Pix', dataInicio: '2027-01-01', limite: 3).ativos, 3);
    });
  });
  group('relatório por aluno', () {
    late int carla;
    late int dani;

    setUp(() async {
      final clientes = ClientesRepo(db);
      final recibos = RecibosRepo(db);
      carla = await clientes.criar(nome: 'Carla');
      dani = await clientes.criar(nome: 'Dani');
      // Carla tem dois alunos (João escrito de dois jeitos) e um recibo sem aluno; Dani também tem um João.
      await salvarRecibo(
        recibos,
        clienteId: carla,
        aluno: 'João',
        total: 10000,
        mes: 1,
        ano: 2028,
        pagamentos: [pagamento(10000, data: '2028-01-10')],
      );
      await salvarRecibo(recibos, clienteId: carla, aluno: ' JOAO ', total: 10000, mes: 2, ano: 2028);
      await salvarRecibo(
        recibos,
        clienteId: carla,
        aluno: 'Maria',
        total: 20000,
        mes: 1,
        ano: 2028,
        pagamentos: [pagamento(5000, data: '2028-01-10')],
      );
      await salvarRecibo(recibos, clienteId: carla, aluno: '', total: 7000, mes: 3, ano: 2028);
      await salvarRecibo(
        recibos,
        clienteId: dani,
        aluno: 'João',
        total: 30000,
        mes: 1,
        ano: 2028,
        pagamentos: [pagamento(30000, data: '2028-01-12')],
      );
    });

    Future<RelatorioClientes> porAluno(FiltrosRelatorio f) => relatorios.relatorioClientes(f, porAluno: true);
    List<String> grupos(RelatorioClientes r) => [for (final g in r.grupos) '${g.aluno}/${g.nome}'];

    test('agrupa por responsável + aluno, sem diferenciar acento nem maiúscula', () async {
      final r = await porAluno(const FiltrosRelatorio(anoParcela: 2028));
      expect(grupos(r), ['/Carla', 'João/Carla', 'João/Dani', 'Maria/Carla']);
      final joaoCarla = r.grupos[1];
      expect(joaoCarla.recibos.length, 2);
      expect(
        (joaoCarla.meses[0], joaoCarla.meses[1], joaoCarla.meses[2]),
        (SituacaoMes.quitado, SituacaoMes.pendente, SituacaoMes.semRecibo),
      );
      expect(r.contratado.total, 77000); // os totais batem com a visão por cliente
      expect((await relatorios.relatorioClientes(const FiltrosRelatorio(anoParcela: 2028))).contratado.total, 77000);
    });

    test('filtros de cliente e aluno combinados, nas duas visões', () async {
      final joaoCarla = chaveAluno(carla, 'Joao');
      expect(grupos(await porAluno(FiltrosRelatorio(anoParcela: 2028, clienteIds: {carla}))), [
        '/Carla',
        'João/Carla',
        'Maria/Carla',
      ]);
      expect(grupos(await porAluno(FiltrosRelatorio(anoParcela: 2028, alunos: {joaoCarla}))), ['João/Carla']);

      // Visão por cliente com um aluno: só os recibos dele, e o calendário só com eles.
      final c = await relatorios.relatorioClientes(FiltrosRelatorio(anoParcela: 2028, alunos: {joaoCarla}));
      expect(c.grupos.single.nome, 'Carla');
      expect(c.grupos.single.recibos.length, 2);
      expect(c.grupos.single.meses[2], SituacaoMes.semRecibo); // o recibo sem aluno de março ficou de fora
      expect(c.contratado.total, 20000);

      // Cliente e aluno de outro cliente: nada.
      expect(
        grupos(await porAluno(FiltrosRelatorio(anoParcela: 2028, clienteIds: {dani}, alunos: {joaoCarla}))),
        isEmpty,
      );
    });

    test('a seleção ganha do limite; sem seleção o limite corta pelo maior pago', () async {
      expect(grupos(await porAluno(const FiltrosRelatorio(anoParcela: 2028, limite: 1))), ['João/Dani']);
      expect(grupos(await porAluno(FiltrosRelatorio(anoParcela: 2028, limite: 1, clienteIds: {carla}))).length, 3);
      final dois = {chaveAluno(carla, 'Maria'), chaveAluno(dani, 'João')};
      expect(grupos(await porAluno(FiltrosRelatorio(anoParcela: 2028, limite: 1, alunos: dois))), [
        'João/Dani',
        'Maria/Carla',
      ]);
      expect(
        FiltrosRelatorio(anoParcela: 2028, limite: 1, clienteIds: {carla}).descricaoFiltros,
        isNot(contains('Top')),
      );
      expect(const FiltrosRelatorio(anoParcela: 2028, limite: 1).descricaoFiltros, contains('Top 1'));
    });

    test('alunos do ano para o filtro, com o responsável e "Aluno não informado"', () async {
      final alunos = await relatorios.alunosDoAno(2028);
      expect(
        [for (final a in alunos) '${a.nome}/${a.clienteNome}'],
        ['$alunoNaoInformado/Carla', 'João/Carla', 'João/Dani', 'Maria/Carla'],
      );
      expect(alunos[1].chave, chaveAluno(carla, 'joão'));
      expect(await relatorios.alunosDoAno(2031), isEmpty);
      await expectLater(
        relatorios.relatorioClientes(FiltrosRelatorio(anoParcela: 2028, alunos: {for (var i = 0; i < 501; i++) '$i'})),
        erro('A seleção de alunos é inválida ou excede o limite.'),
      );
    });
  });
}
