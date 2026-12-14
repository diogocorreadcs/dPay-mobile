import 'dart:io';

import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/shared/cobranca.dart';
import 'package:dpay_mobile/shared/preferencias.dart';
import 'package:dpay_mobile/shared/suporte.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// Novidades da v1.1.0: pagamento rápido, cobrança com variáveis, índices da v6, tema e preferências.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized(); // trocarTema percorre a árvore de widgets

  group('pagamento rápido e parcial', () {
    late Database db;
    late RecibosRepo recibos;
    late int reciboId;

    setUp(() async {
      db = await bancoDeTeste();
      recibos = RecibosRepo(db);
      final cliente = await ClientesRepo(db).criar(nome: 'Marta Lima', telefone: '(69) 99999-0000');
      reciboId = await salvarRecibo(recibos, clienteId: cliente, total: 35000, pagamentos: [pagamento(10000)]);
    });
    tearDown(() => db.close());

    test('parcial soma ao pago e o falta é recalculado; quitar fecha o saldo', () async {
      await recibos.registrarPagamento(reciboId, valor: 5000, data: '2026-03-10', forma: 'Dinheiro');
      var r = (await recibos.buscar(reciboId))!;
      expect((r.valorPago, r.saldo, r.quitado), (15000, 20000, false));

      await recibos.registrarPagamento(reciboId, data: '2026-03-11', forma: 'Pix');
      r = (await recibos.buscar(reciboId))!;
      expect((r.valorPago, r.saldo, r.quitado), (35000, 0, true));
      expect((await recibos.pagamentos(reciboId)).map((p) => p.valor), [10000, 5000, 20000]);
    });

    test('recusa valor acima do que falta, recibo quitado, assinado e dados inválidos', () async {
      await expectLater(
        recibos.registrarPagamento(reciboId, valor: 25001, data: '2026-03-10', forma: 'Pix'),
        throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', contains('passa do que falta'))),
      );
      await expectLater(
        recibos.registrarPagamento(reciboId, valor: 100, data: '2026-02-31', forma: 'Pix'),
        throwsA(isA<DpayErro>()),
      );
      await expectLater(
        recibos.registrarPagamento(reciboId, valor: 100, data: '2026-03-10', forma: 'Boleto'),
        throwsA(isA<DpayErro>()),
      );
      await recibos.registrarAssinatura(reciboId, ParteAssinatura.empresa, true);
      await expectLater(
        recibos.registrarPagamento(reciboId, data: '2026-03-10', forma: 'Pix'),
        throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', contains('assinaturas'))),
      );
      await recibos.registrarAssinatura(reciboId, ParteAssinatura.empresa, false);
      await recibos.registrarPagamento(reciboId, data: '2026-03-10', forma: 'Pix');
      await expectLater(
        recibos.registrarPagamento(reciboId, valor: 1, data: '2026-03-10', forma: 'Pix'),
        throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', 'Este recibo já está quitado.')),
      );
      expect((await recibos.buscar(reciboId))!.valorPago, 35000); // nenhuma tentativa recusada gravou
    });
  });

  test('mensagem de cobrança troca as variáveis e limpa as vazias', () async {
    final db = await bancoDeTeste();
    addTearDown(db.close);
    final recibos = RecibosRepo(db);
    final cliente = await ClientesRepo(db).criar(nome: 'Marta Lima Souza');
    final id = await salvarRecibo(
      recibos,
      clienteId: cliente,
      total: 35000,
      aluno: 'Lia',
      mes: 3,
      pagamentos: [pagamento(15000)],
    );
    final r = (await recibos.buscar(id))!;
    final hoje = DateTime(2026, 3, 13);
    final tudo = variaveisCobranca.map((v) => v.$1).join('|');
    expect(
      mensagemCobranca(
        tudo,
        r,
        'Van Escolar Sol',
        pix: 'Pix: 123',
        hoje: hoje,
      ).replaceAll('\u00a0', ' '), // R\$ com espaço fixo
      'Marta Lima Souza|Marta|Lia|março|2026|março de 2026|13|13/03/2026|R\$ 350,00|R\$ 150,00|R\$ 200,00|'
      '${r.codigo}|Transporte escolar|Van Escolar Sol|Pix: 123',
    );
    expect(mensagemCobranca('Oi %PRIMEIRO_NOME%, %xyz%', r, '', hoje: hoje), 'Oi Marta, %xyz%');
    final padrao = mensagemCobranca(modeloCobrancaPadrao, r, '', hoje: hoje).replaceAll('\u00a0', ' ');
    expect(padrao, startsWith('Olá, Marta! Tudo bem?'));
    expect(padrao, contains('Restante: R\$ 200,00'));
    expect(padrao, isNot(contains('respeito')));
    expect(padrao, endsWith('Atenciosamente,')); // sem empresa, a última linha some
    expect(padrao.split('\n'), hasLength(5)); // sem Pix, a linha %pix% também some
    final comPix = mensagemCobranca(modeloCobrancaPadrao, r, 'Van', pix: 'Pix (CPF): 1', hoje: hoje);
    expect(comPix.split('\n')[3], 'Pix (CPF): 1');
    expect(mensagemCobranca('A  %aluno%  B', r, '', hoje: hoje).contains('  '), isFalse);
  });

  test('migração v5 -> v6 só cria índices e mantém os dados', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final pasta = await Directory.systemTemp.createTemp('dpay-v6');
    addTearDown(() => pasta.delete(recursive: true));
    final caminho = p.join(pasta.path, 'dpay.db');
    final v5 = await abrirBanco(caminho, 5);
    final cliente = await ClientesRepo(v5).criar(nome: 'Ana');
    // Inserção direta: o RecibosRepo atual já usa colunas da v7.
    final id = await v5.insert('recibos', {
      'cliente_id': cliente,
      'descricao': 'Transporte',
      'valor_total': 1000,
      'criado_em': '2026-03-01T12:00:00.000Z',
    });
    await v5.insert('recibo_pagamentos', {
      'recibo_id': id,
      'data_pagamento': '2026-03-02',
      'valor': 1000,
      'forma_pagamento': 'Pix',
    });
    await v5.close();

    final v6 = await abrirBanco(caminho, 6);
    addTearDown(v6.close);
    final indices = {
      for (final r in await v6.rawQuery("SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%'"))
        r['name'],
    };
    expect(indices, containsAll(['idx_recibos_criado', 'idx_pagamentos_recibo_valor', 'idx_clientes_nome']));
    expect(indices, isNot(contains('idx_pagamentos_recibo')));
    expect((await v6.rawQuery('SELECT SUM(valor) AS s FROM recibo_pagamentos')).first['s'], 1000);
    final plano = await v6.rawQuery('EXPLAIN QUERY PLAN SELECT SUM(valor) FROM recibo_pagamentos WHERE recibo_id = ?', [
      id,
    ]);
    expect(plano.map((l) => l['detail']).join(), contains('COVERING INDEX idx_pagamentos_recibo_valor'));
  });

  test('tema escuro troca a paleta, e as preferências voltam depois de reabrir', () async {
    final pasta = await Directory.systemTemp.createTemp('dpay-pref');
    addTearDown(() async {
      temaEscuro = false;
      modeloCobranca = modeloCobrancaPadrao;
      await pasta.delete(recursive: true);
    });
    final claro = (corTexto, corSuperficie, dpayTema.brightness);
    await carregarPreferencias(pasta.path);
    await trocarTema(true);
    await salvarModeloCobranca('Oi %cliente%');
    expect((corTexto, corSuperficie, dpayTema.brightness) == claro, isFalse);
    expect(dpayTema.brightness, Brightness.dark);
    expect(corTinta, claro.$1); // assinatura continua com traço escuro

    temaEscuro = false;
    modeloCobranca = '';
    await carregarPreferencias(pasta.path);
    expect((temaEscuro, modeloCobranca), (true, 'Oi %cliente%'));

    await salvarModeloCobranca('   ');
    expect(modeloCobranca, modeloCobrancaPadrao); // vazio volta para a mensagem pronta
  });

  test('número do suporte formatado e fora do código', () {
    expect(numeroSuporteFormatado('5511912345678'), '+55 (11) 91234-5678');
    expect(numeroSuporte, isEmpty); // nos testes não há --dart-define-from-file=.env
  });
}
