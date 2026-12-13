import 'package:dpay_mobile/theme.dart';
import 'package:dpay_mobile/widgets/assinatura.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('assinatura: Desfazer, tela cheia na horizontal e orientação restaurada ao fechar', (tester) async {
    final orientacoes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (chamada) async {
      if (chamada.method == 'SystemChrome.setPreferredOrientations') orientacoes.add(chamada.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final assinatura = AssinaturaDesenhada();
    addTearDown(assinatura.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: dpayTema,
        home: Scaffold(
          body: Column(
            children: [
              AcoesAssinatura(assinatura: assinatura, descricao: 'Área'),
              AreaAssinatura(assinatura: assinatura, descricao: 'Área'),
            ],
          ),
        ),
      ),
    );
    final area = find.byType(AreaAssinatura);
    await tester.dragFrom(tester.getCenter(area), const Offset(60, 10));
    await tester.dragFrom(tester.getCenter(area) - const Offset(80, 0), const Offset(40, 0));
    await tester.pump();
    expect(assinatura.vazia, isFalse);

    await tester.tap(find.text('Desfazer'));
    await tester.pump();
    expect(assinatura.vazia, isFalse); // só o último traço saiu
    await tester.tap(find.text('Desfazer'));
    await tester.pump();
    expect(assinatura.vazia, isTrue);

    await tester.tap(find.text('Assinar em tela cheia'));
    await tester.pumpAndSettle();
    expect(orientacoes.single, ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight']);
    // Traço na tela cheia vai para a mesma assinatura.
    await tester.dragFrom(tester.getCenter(find.byType(AreaAssinatura).last), const Offset(100, 20));
    await tester.tap(find.text('Concluir'));
    await tester.pumpAndSettle();
    expect(orientacoes.last, isEmpty);
    expect(assinatura.vazia, isFalse);
    expect((await tester.runAsync(assinatura.png))!.length, greaterThan(0));
  });
}
