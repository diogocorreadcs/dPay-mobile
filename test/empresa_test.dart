import 'dart:io';
import 'dart:typed_data';

import 'package:dpay_mobile/db/clientes_repo.dart';
import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/db/empresa_repo.dart';
import 'package:dpay_mobile/db/recibos_repo.dart';
import 'package:dpay_mobile/screens/empresa_screen.dart';
import 'package:dpay_mobile/screens/recibo_visualizacao_screen.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:dpay_mobile/widgets/pdf_acoes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

Matcher erro(String mensagem) => throwsA(isA<DpayErro>().having((e) => e.mensagem, 'mensagem', mensagem));

void main() {
  late Directory pasta;
  late Database db;
  late EmpresaRepo empresa;

  setUp(() async {
    await bancoDeTeste().then((b) => b.close()); // configura o sqflite_ffi
    pasta = await Directory.systemTemp.createTemp('dpay_empresa_');
    db = await abrirBanco(p.join(pasta.path, 'dpay.db'));
    empresa = EmpresaRepo(db);
    addTearDown(() async {
      if (db.isOpen) await db.close();
      await pasta.delete(recursive: true);
    });
  });

  test('logo dos PDFs: só a logo cadastrada da empresa, nunca a marca do dPay', () async {
    expect(await logoDoPdf(empresa, await empresa.obter()), isNull); // sem logo cadastrada

    final nome = await empresa.guardarImagem(prefixoLogo, 'png', png);
    await empresa.salvar(nome: 'Transportes Ana', logo: nome);
    expect(await logoDoPdf(empresa, await empresa.obter()), png);

    File(p.join(empresa.pastaMidia, nome)).deleteSync(); // arquivo sumiu: sem logo, sem substituta
    expect(await logoDoPdf(empresa, await empresa.obter()), isNull);
  });

  test('migração v2 -> v3 cria a empresa em branco e preserva os clientes', () async {
    await db.close();
    final caminho = p.join(pasta.path, 'v2.db');
    final v2 = await abrirBanco(caminho, 2);
    await ClientesRepo(v2).criar(nome: 'Ana');
    await v2.close();

    db = await abrirBanco(caminho, 3);
    expect(await db.getVersion(), 3);
    final e = await EmpresaRepo(db).obter();
    expect((e.nomeFantasia, e.cnpj, e.logo, e.nomeExibicao), ('', '', null, 'Empresa'));
    expect((await ClientesRepo(db).listar()).single.nome, 'Ana');
    await expectLater(db.insert('empresa', {'id': 2, 'updated_at': 'x'}), throwsA(isA<DatabaseException>()));
  });

  test('salvar: nome obrigatório, CNPJ validado e CNPJ e telefone só com dígitos', () async {
    await expectLater(empresa.salvar(nome: '  '), erro('Informe o nome da empresa.'));
    await expectLater(empresa.salvar(nome: 'dPay', cnpj: '11.222.333/0001-00'), erro('Informe um CNPJ válido.'));

    await empresa.salvar(
      nome: ' Transportes Ana ',
      razaoSocial: 'Ana Transportes LTDA',
      cnpj: '11.222.333/0001-81',
      telefone: '(11) 98765-4321',
    );
    final e = await empresa.obter();
    expect((e.nomeFantasia, e.cnpj, e.telefone), ('Transportes Ana', '11222333000181', '11987654321'));
  });

  test('imagens: só PNG, JPG ou WebP até 5 MB, e nome sem pasta', () async {
    const mensagem = 'Escolha uma imagem PNG, JPG ou WebP de até 5 MB.';
    await expectLater(empresa.guardarImagem(prefixoLogo, 'gif', png), erro(mensagem));
    await expectLater(empresa.guardarImagem(prefixoLogo, 'png', Uint8List(0)), erro(mensagem));
    await expectLater(empresa.guardarImagem(prefixoLogo, 'png', Uint8List(limiteImagemBytes + 1)), erro(mensagem));

    final nome = await empresa.guardarImagem(prefixoLogo, 'PNG', png);
    expect(nome, endsWith('.png'));
    expect(empresa.imagem(nome)!.readAsBytesSync(), png);
    expect(empresa.imagem('../dpay.db'), isNull);
    await expectLater(
      empresa.salvar(nome: 'dPay', logo: '../dpay.db'),
      erro('O arquivo local de mídia não foi encontrado.'),
    );
  });

  test('trocar a imagem apaga a antiga e as não salvas, e preserva outros arquivos da pasta', () async {
    final antigo = await empresa.guardarImagem(prefixoLogo, 'png', png);
    await empresa.salvar(nome: 'dPay', logo: antigo);
    final abandonada = await empresa.guardarImagem(prefixoAssinatura, 'png', png);
    final outro = File(p.join(empresa.pastaMidia, 'assinatura-cliente-1.png'))..writeAsBytesSync(png);
    final novo = await empresa.guardarImagem(prefixoLogo, 'jpg', png);

    await empresa.salvar(nome: 'dPay', logo: novo);

    expect((await empresa.obter()).logo, novo);
    expect(empresa.imagem(novo), isNotNull);
    expect(empresa.imagem(antigo), isNull);
    expect(empresa.imagem(abandonada), isNull);
    expect(outro.existsSync(), isTrue);
  });

  group('telas', () {
    Future<void> abrir(WidgetTester tester, Widget tela) async {
      telaAlta(tester);
      await tester.pumpWidget(MaterialApp(theme: dpayTema, home: tela));
      await esperarBanco(tester);
    }

    testWidgets('Empresa: salvar sem nome mostra o erro; desenhar e salvar grava a assinatura', (tester) async {
      await abrir(tester, EmpresaScreen(db: db, aoTrocarBanco: (_) {}));
      expect(find.text('Perfil da empresa'), findsOneWidget);

      await tester.tap(find.text('Salvar perfil'));
      await esperarBanco(tester);
      expect(find.text('Informe o nome da empresa.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Nome da empresa *'), 'Transportes Ana');
      final area = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Área para desenhar a assinatura da empresa',
      );
      await tester.drag(area, const Offset(120, 20));
      await tester.pump();
      await tester.tap(find.text('Salvar perfil'));
      for (var i = 0; i < 4; i++) {
        await esperarBanco(tester); // o PNG (toImage) e o banco completam fora do relógio falso
      }

      final salva = (await tester.runAsync(empresa.obter))!;
      expect(salva.nomeFantasia, 'Transportes Ana');
      expect(salva.assinatura, startsWith('$prefixoAssinatura-'));
      expect(empresa.imagem(salva.assinatura), isNotNull);
      expect(find.text('Perfil da empresa salvo.'), findsOneWidget);
    });

    testWidgets('visualização do recibo mostra o cabeçalho da empresa', (tester) async {
      final reciboId = (await tester.runAsync(() async {
        await empresa.salvar(
          nome: 'Transportes Ana',
          razaoSocial: 'Ana Transportes LTDA',
          cnpj: '11222333000181',
          telefone: '11987654321',
        );
        final clienteId = await ClientesRepo(db).criar(nome: 'Bia');
        return salvarRecibo(RecibosRepo(db), clienteId: clienteId);
      }))!;

      await abrir(
        tester,
        ReciboVisualizacaoScreen(recibos: RecibosRepo(db), clientes: ClientesRepo(db), reciboId: reciboId),
      );
      expect(find.text('Transportes Ana'), findsNWidgets(2)); // cabeçalho e bloco de assinatura
      expect(find.text('Ana Transportes LTDA'), findsOneWidget);
      expect(find.text('CNPJ: 11.222.333/0001-81'), findsOneWidget);
      expect(find.text('(11) 98765-4321'), findsOneWidget);
      expect(find.text('Compartilhar PDF'), findsOneWidget);
      expect(find.text('Salvar PDF'), findsOneWidget);
    });
  });
}
