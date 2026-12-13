import 'dart:convert';
import 'dart:io';

import 'package:dpay_mobile/screens/manual_screen.dart';
import 'package:dpay_mobile/shared/manual_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

// PNG 1x1 transparente.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

void main() {
  test('o manual é um PDF com as seções do app', () async {
    final pdf = await gerarManualPdf();
    expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
    expect(pdf.length, greaterThan(5000));
    // Para distribuir o arquivo: DPAY_MANUAL_SAIDA=<caminho.pdf> flutter test test/manual_test.dart
    final saida = Platform.environment['DPAY_MANUAL_SAIDA'];
    if (saida != null) File(saida).writeAsBytesSync(pdf);
  });

  testWidgets('o visualizador troca de página e fecha', (tester) async {
    final chamadas = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canalPdf, (call) async {
      chamadas.add(call.method);
      return switch (call.method) {
        'abrir' => 3,
        'pagina' => _png,
        _ => null,
      };
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canalPdf, null));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ManualScreen())),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await esperarBanco(tester); // a geração do PDF roda fora do relógio falso
    await tester.pumpAndSettle(); // fim da transição de rota
    expect(find.text('Página 1 de 3 · pince para ampliar'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);

    await tester.tap(find.byTooltip('Próxima página'));
    await tester.pumpAndSettle();
    expect(find.text('Página 2 de 3 · pince para ampliar'), findsOneWidget);

    // Pinça com dois dedos: a página aumenta e o arrasto passa a mover a página, sem trocar de página.
    final imagem = find.ancestor(of: find.byType(Image), matching: find.byType(DecoratedBox)).first; // a moldura
    final antes = tester.getRect(imagem).width;
    final centro = tester.getCenter(find.byType(InteractiveViewer));
    final dedo1 = await tester.startGesture(centro - const Offset(40, 0));
    final dedo2 = await tester.startGesture(centro + const Offset(40, 0), pointer: 2);
    for (var i = 0; i < 10; i++) {
      await dedo1.moveBy(const Offset(-10, 0));
      await dedo2.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await dedo1.up();
    await dedo2.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(imagem).width, greaterThan(antes * 2));
    await tester.drag(find.byType(InteractiveViewer), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Página 2 de 3 · pince para ampliar'), findsOneWidget);

    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('abrir'), findsOneWidget);
    expect(chamadas, containsAllInOrder(['abrir', 'pagina', 'fechar']));
  });
}
