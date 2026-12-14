import 'dart:convert';
import 'dart:io';

import 'package:dpay_mobile/db/backup.dart';
import 'package:dpay_mobile/db/catalogo_repo.dart';
import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/empresa_repo.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/screens/recibos_screen.dart';
import 'package:dpay_mobile/shared/bloqueio.dart';
import 'package:dpay_mobile/shared/cobranca.dart';
import 'package:dpay_mobile/shared/money.dart';
import 'package:dpay_mobile/shared/preferencias.dart';
import 'package:dpay_mobile/shared/relatorio_periodo.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// Novidades da v1.2.0: indicadores, atrasados, recorrentes, catálogo, observação, Pix, período, backup e PIN.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late RecibosRepo recibos;
  late int cliente;

  setUp(() async {
    db = await bancoDeTeste();
    recibos = RecibosRepo(db);
    cliente = await ClientesRepo(db).criar(nome: 'Marta Lima');
  });
  tearDown(() => db.close());

  test('migração v6 -> v7 acrescenta colunas com padrão e o catálogo, sem mudar os dados', () async {
    final pasta = await Directory.systemTemp.createTemp('dpay-v7');
    addTearDown(() => pasta.delete(recursive: true));
    final caminho = p.join(pasta.path, 'dpay.db');
    final v6 = await abrirBanco(caminho, 6);
    final c = await v6.insert('clientes', {'nome': 'Ana', 'created_at': 'x', 'updated_at': 'x'});
    final id = await v6.insert('recibos', {
      'cliente_id': c,
      'descricao': 'Antigo',
      'valor_total': 5000,
      'criado_em': '2026-01-10T12:00:00.000Z',
      'parcela_artigo': 'do',
      'parcela_nome_aluno': 'Leo',
      'parcela_mes': 1,
      'parcela_ano': 2026,
    });
    await v6.insert('recibo_pagamentos', {
      'recibo_id': id,
      'data_pagamento': '2026-01-15',
      'valor': 2000,
      'forma_pagamento': 'Pix',
    });
    await v6.close();

    final v7 = await abrirBanco(caminho);
    addTearDown(v7.close);
    expect(versaoDoBanco, 7);
    final r = (await RecibosRepo(v7).buscar(id))!;
    expect((r.valorTotal, r.valorPago, r.recorrente, r.descricao), (5000, 2000, false, 'Antigo'));
    expect((await RecibosRepo(v7).pagamentos(id)).single.observacao, '');
    expect((await EmpresaRepo(v7).obter()).pix, '');
    expect(await CatalogoRepo(v7).listar(), isEmpty);
  });

  test('situação: parcial, atrasado pela competência e recebido no mês pela data do pagamento', () async {
    final hoje = DateTime(2026, 4, 20);
    final marco = await salvarRecibo(recibos, clienteId: cliente, total: 30000, pagamentos: [pagamento(10000)]);
    final abril = await salvarRecibo(
      recibos,
      clienteId: cliente,
      mes: 4,
      total: 30000,
      pagamentos: [
        pagamento(5000, data: '2026-04-02'),
        pagamento(7000, data: '2026-04-30'),
      ],
    );
    final quitado = await salvarRecibo(recibos, clienteId: cliente, mes: 2, total: 100, pagamentos: [pagamento(100)]);
    final r = {for (final x in await recibos.listar()) x.id: x};
    expect((r[marco]!.parcial, r[marco]!.atrasado(hoje)), (true, true));
    expect((r[abril]!.parcial, r[abril]!.atrasado(hoje)), (true, false)); // mês atual não é atrasado
    expect((r[quitado]!.parcial, r[quitado]!.atrasado(hoje)), (false, false));
    expect(await recibos.recebidoNoMes(hoje), 12000); // 5.000 + 7.000; o de março (05/03) fica fora
    expect(await recibos.recebidoNoMes(DateTime(2026, 3, 1)), 10100);
  });

  test('recorrentes: gera o mês seguinte uma vez por série e para quando a marca sai', () async {
    final hoje = DateTime(2026, 4, 5);
    await salvarRecibo(
      recibos,
      clienteId: cliente,
      descricao: 'Transporte escolar do aluno Pedro, referente ao mês Março/2026.',
      recorrente: true,
      total: 35000,
      pagamentos: [pagamento(35000)],
    );
    await salvarRecibo(recibos, clienteId: cliente, aluno: 'Lia', recorrente: false); // série sem recorrência
    expect(RecibosRepo.recorrentesPendentes(await recibos.listar(), hoje), hasLength(1));

    expect(await recibos.gerarRecorrentes(hoje), 1);
    final novo = (await recibos.listar()).first;
    expect(
      (novo.parcelaMes, novo.parcelaAno, novo.valorTotal, novo.valorPago, novo.recorrente),
      (4, 2026, 35000, 0, true),
    );
    expect(novo.descricao, 'Transporte escolar do aluno Pedro, referente ao mês Abril/2026.');
    expect(novo.notaFiscal, isFalse);
    // Já tem o de abril: nada a gerar no mesmo mês, mesmo tocando de novo.
    expect(await recibos.gerarRecorrentes(hoje), 0);
    // Em maio volta a aparecer; desmarcar o mais recente encerra a série.
    expect(RecibosRepo.recorrentesPendentes(await recibos.listar(), DateTime(2026, 5, 1)), hasLength(1));
    await salvarRecibo(recibos, id: novo.id, clienteId: cliente, mes: 4, recorrente: false);
    expect(RecibosRepo.recorrentesPendentes(await recibos.listar(), DateTime(2026, 5, 1)), isEmpty);
  });

  test('observação nos pagamentos: no extrato do editor e no pagamento rápido, com limite', () async {
    final id = await salvarRecibo(
      recibos,
      clienteId: cliente,
      total: 30000,
      pagamentos: [(data: '2026-03-05', valor: 10000, forma: 'Dinheiro', observacao: '  pagou na escola ')],
    );
    await recibos.registrarPagamento(id, valor: 5000, data: '2026-03-06', forma: 'Pix', observacao: 'metade do saldo');
    final extrato = await recibos.pagamentos(id);
    expect(extrato.map((e) => e.observacao), ['pagou na escola', 'metade do saldo']);
    expect((await recibos.buscar(id))!.saldo, 15000);
    await expectLater(
      recibos.registrarPagamento(id, valor: 100, data: '2026-03-06', forma: 'Pix', observacao: 'x' * 201),
      throwsA(isA<DpayErro>()),
    );
  });

  test('catálogo: cria, edita, ordena, recusa inválido e exclui', () async {
    final catalogo = CatalogoRepo(db);
    await catalogo.salvar(descricao: 'Transporte integral', valor: 45000);
    await catalogo.salvar(descricao: 'Meio período', valor: 30000);
    var itens = await catalogo.listar();
    expect(itens.map((i) => i.descricao), ['Meio período', 'Transporte integral']);
    await catalogo.salvar(id: itens.first.id, descricao: 'Meio período (manhã)', valor: 32000);
    itens = await catalogo.listar();
    expect((itens.first.descricao, itens.first.valor), ('Meio período (manhã)', 32000));
    await expectLater(catalogo.salvar(descricao: ' ', valor: 100), throwsA(isA<DpayErro>()));
    await expectLater(catalogo.salvar(descricao: 'Zero', valor: 0), throwsA(isA<DpayErro>()));
    await catalogo.excluir(itens.first.id);
    expect(await catalogo.listar(), hasLength(1));
  });

  test('mensagem padrão nova (sem "com todo o respeito") e a antiga não salva é trocada', () async {
    final id = await salvarRecibo(recibos, clienteId: cliente, total: 35000, pagamentos: [pagamento(15000)]);
    final r = (await recibos.buscar(id))!;
    final msg = mensagemCobranca(
      modeloCobrancaPadrao,
      r,
      'Van Sol',
      pix: 'Pix (CPF): 123',
      hoje: DateTime(2026, 3, 13),
    );
    expect(msg.replaceAll(' ', ' ').split('\n'), [
      'Olá, Marta! Tudo bem?',
      'Segue o resumo da sua parcela referente a março de 2026 (${r.codigo}):',
      'Total: R\$ 350,00 · Pago: R\$ 150,00 · Restante: R\$ 200,00',
      'Pix (CPF): 123',
      'Caso o pagamento já tenha sido realizado, desconsidere esta mensagem.',
      'Atenciosamente,',
      'Van Sol',
    ]);
    for (final v in ['%primeiro_nome%', '%competencia%', '%recibo%', '%total%', '%pago%', '%falta%', '%empresa%']) {
      expect(modeloCobrancaPadrao, contains(v));
    }

    final pasta = await Directory.systemTemp.createTemp('dpay-modelo');
    addTearDown(() => pasta.delete(recursive: true));
    File(p.join(pasta.path, 'preferencias.json')).writeAsStringSync(jsonEncode({'modeloCobranca': modeloCobrancaV110}));
    await carregarPreferencias(pasta.path);
    expect(modeloCobranca, modeloCobrancaPadrao);
    File(p.join(pasta.path, 'preferencias.json')).writeAsStringSync(jsonEncode({'modeloCobranca': 'Meu texto'}));
    await carregarPreferencias(pasta.path);
    expect(modeloCobranca, 'Meu texto'); // personalizada continua
    modeloCobranca = modeloCobrancaPadrao;
  });

  test('Pix da empresa: salvo, limitado e lido na cobrança', () async {
    final empresa = EmpresaRepo(db);
    await empresa.salvar(nome: 'Van Sol', pix: '  Pix (CPF): 123.456.789-00 ');
    expect((await empresa.obter()).pix, 'Pix (CPF): 123.456.789-00');
    await expectLater(empresa.salvar(nome: 'Van Sol', pix: 'x' * 301), throwsA(isA<DpayErro>()));
    await empresa.salvar(nome: 'Van Sol 2'); // sem pix: mantém o anterior
    expect((await empresa.obter()).pix, 'Pix (CPF): 123.456.789-00');
  });

  test('relatório do período: recebido pela data, recibos pela competência, CSV e PDF', () async {
    await salvarRecibo(
      recibos,
      clienteId: cliente,
      mes: 3,
      total: 30000,
      pagamentos: [(data: '2026-03-10', valor: 10000, forma: 'Pix', observacao: 'adiantado; parte')],
    );
    await salvarRecibo(recibos, clienteId: cliente, mes: 3, total: 20000, pagamentos: [pagamento(20000)]);
    await salvarRecibo(
      recibos,
      clienteId: cliente,
      mes: 4,
      total: 50000,
      pagamentos: [pagamento(1000, data: '2026-03-31')], // pago em março, recibo de abril
    );
    final r = await consultarPeriodo(recibos, '2026-03-01', '2026-03-31');
    expect(r.recebido, 10000 + 20000 + 1000);
    expect(r.recibos, hasLength(2)); // o de abril fica fora
    expect((r.contratado, r.pagoDosRecibos, r.emAberto), (50000, 30000, 20000));
    expect((r.quitados, r.parciais, r.abertos), (1, 1, 0));

    final bytes = gerarCsvPeriodo(r);
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]); // BOM: o Excel abre com acentos
    final csv = utf8.decode(bytes);
    expect(csv, contains('Recebido no período;310,00'));
    expect(csv, contains('"adiantado; parte"')); // campo com ; vai entre aspas
    expect(csv, contains('Situação'));
    final pdf = await gerarPdfPeriodo(r, empresa: 'Van Sol');
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    await expectLater(consultarPeriodo(recibos, '2026-04-01', '2026-03-01'), throwsA(isA<DpayErro>()));
  });

  test('conferência do backup conta clientes, recibos, pagamentos e catálogo sem restaurar', () async {
    final pasta = await Directory.systemTemp.createTemp('dpay-resumo');
    addTearDown(() => pasta.delete(recursive: true));
    final arquivo = await abrirBanco(p.join(pasta.path, 'dpay.db'));
    addTearDown(arquivo.close);
    final c = await ClientesRepo(arquivo).criar(nome: 'Bia');
    await salvarRecibo(RecibosRepo(arquivo), clienteId: c, pagamentos: [pagamento(100), pagamento(200)]);
    await CatalogoRepo(arquivo).salvar(descricao: 'Integral', valor: 100);
    final zip = File(p.join(pasta.path, 'backup.zip'))..writeAsBytesSync(await gerarBackup(arquivo));

    final resumo = await resumirBackup(arquivo, zip.path);
    expect((resumo.clientes, resumo.recibos, resumo.pagamentos, resumo.itensCatalogo, resumo.imagens), (1, 1, 2, 1, 0));
    expect(Directory(p.join(pasta.path, 'conferencia')).existsSync(), isFalse); // pasta temporária apagada
    expect((await contarDados(arquivo.path)).recibos, 1); // nada foi trocado
  });

  group('bloqueio por PIN', () {
    late Directory pasta;
    setUp(() async {
      pasta = await Directory.systemTemp.createTemp('dpay-pin');
      await carregarPreferencias(pasta.path);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canalBloqueio, (
        call,
      ) async {
        if (call.method != 'resumo') return null;
        return base64.encode(utf8.encode('${(call.arguments as Map)['texto']}').reversed.toList());
      });
    });
    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canalBloqueio, null);
      await desativarBloqueio();
      await pasta.delete(recursive: true);
    });

    test('cria, confere, guarda fora do banco, recusa PIN curto e desliga com o código de ativação', () async {
      expect(bloqueioAtivo, isFalse);
      await expectLater(definirPin('12'), throwsA(isA<DpayErro>()));
      await definirPin('2468');
      expect(bloqueioAtivo, isTrue);
      expect(await conferirPin('2468'), isTrue);
      expect(await conferirPin('1357'), isFalse);
      final gravado = File(p.join(pasta.path, 'preferencias.json')).readAsStringSync();
      expect(gravado, isNot(contains('2468'))); // só o resumo com sal
      // Reabrir lê o PIN de novo.
      pinResumo = null;
      await carregarPreferencias(pasta.path);
      expect(await conferirPin('2468'), isTrue);

      File(p.join(pasta.path, 'ativacao.json')).writeAsStringSync(jsonEncode({'chave': 'Y0A3CW8261HV055J'}));
      expect(await recuperarComCodigo('JD11-Y0SR-7A8Q-B8E7'), isFalse);
      expect(bloqueioAtivo, isTrue);
      expect(await recuperarComCodigo('y0a3-cw82-61hv-055j'), isTrue);
      expect(bloqueioAtivo, isFalse);
    });
  });

  testWidgets('tela inicial: recebido no mês, atrasados e "Gerar recibos do mês"', (tester) async {
    telaAlta(tester);
    final hoje = DateTime.now();
    final passado = DateTime(hoje.year, hoje.month - 1);
    await tester.runAsync(() async {
      await salvarRecibo(
        recibos,
        clienteId: cliente,
        mes: passado.month,
        ano: passado.year,
        total: 30000,
        recorrente: true,
        pagamentos: [pagamento(12345, data: dataIso(hoje))],
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: dpayTema,
        home: RecibosScreen(recibos: recibos, clientes: ClientesRepo(db)),
      ),
    );
    await esperarBanco(tester);
    expect(find.text(formatCurrency(12345)), findsOneWidget); // recebido no mês
    expect(find.text('Atrasados'), findsNWidgets(2)); // indicador e filtro
    expect(find.text('Atrasado'), findsOneWidget); // status no item
    await tester.tap(find.text('Gerar recibos do mês (1)'));
    await esperarBanco(tester);
    expect(find.text('Gerar recibos do mês (1)'), findsNothing);
    expect(find.textContaining('recibo(s) do mês criado(s)'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Atrasados'));
    await tester.pump();
    expect(find.text('Atrasado'), findsOneWidget); // o novo é do mês atual e sai do filtro
  });
}
