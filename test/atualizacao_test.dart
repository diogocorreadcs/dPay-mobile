import 'dart:io';

import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/shared/atualizacao.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:dpay_mobile/widgets/sobre_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _base = 'https://github.com/diogocorreadcs/dPay-mobile/releases';

void main() {
  test('versaoApp acompanha o version do pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(RegExp(r'^version: (\S+?)\+', multiLine: true).firstMatch(pubspec)!.group(1), versaoApp);
  });

  test('compararVersoes', () {
    expect(compararVersoes('1.0.1', '1.0.0'), greaterThan(0));
    expect(compararVersoes('v1.2.10', '1.2.9'), greaterThan(0));
    expect(compararVersoes('1.0.0', 'v1.0.0'), 0);
    expect(compararVersoes('1.0', '1.0.0'), 0);
    expect(compararVersoes('0.9.9', '1.0.0'), lessThan(0));
    expect(compararVersoes('2.0.0-beta', '1.9.0'), greaterThan(0));
  });

  test('linkSeguro aceita só o APK e a página das releases do repositório, em https', () {
    expect(linkSeguro('$_base/download/v1.0.1/dPay-mobile-1.0.1.apk'), isNotNull);
    expect(linkSeguro('$_base/tag/v1.0.1'), isNotNull);
    expect(linkSeguro('$_base/latest'), isNotNull);
    for (final ruim in [
      '$_base/download/v1.0.1/dPay-Setup.exe',
      'http://github.com/diogocorreadcs/dPay-mobile/releases/download/v1/a.apk',
      'https://evil.com/diogocorreadcs/dPay-mobile/releases/download/v1/a.apk',
      'https://github.com/outro/dPay-mobile/releases/download/v1/a.apk',
      '$_base/download/../../../x/a.apk',
      '$_base/download/v1/a.apk?x=1',
      'não é link',
      null,
    ]) {
      expect(linkSeguro(ruim), isNull, reason: ruim);
    }
  });

  test('lerRelease escolhe o APK, ignora outros arquivos e cai na página da release', () {
    final r = lerRelease({
      'tag_name': 'v99.0.0',
      'body': '  ## Novidades\n- Correções  ',
      'html_url': '$_base/tag/v99.0.0',
      'assets': [
        {'browser_download_url': '$_base/download/v99.0.0/notas.txt'},
        {'browser_download_url': '$_base/download/v99.0.0/dPay-mobile-teste.apk'},
        {'browser_download_url': '$_base/download/v99.0.0/dPay-mobile-99.0.0.apk'},
      ],
    });
    expect((r.versao, r.notas, r.temApk, r.maisNova), ('99.0.0', '## Novidades\n- Correções', true, true));
    expect(r.link.toString(), '$_base/download/v99.0.0/dPay-mobile-99.0.0.apk');

    final semApk = lerRelease({'tag_name': 'v$versaoApp', 'html_url': '$_base/tag/v$versaoApp', 'assets': []});
    expect((semApk.temApk, semApk.maisNova, semApk.link.toString()), (false, false, '$_base/tag/v$versaoApp'));

    final estranha = lerRelease({'tag_name': '9.0.0', 'html_url': 'https://evil.com/x'});
    expect(estranha.link.toString(), '$_base/latest');
    expect(() => lerRelease({'body': 'sem tag'}), throwsA(isA<DpayErro>()));
  });

  group('tela', () {
    Future<void> abrir(WidgetTester tester, SobreApp sobre) => tester.pumpWidget(
      MaterialApp(
        theme: dpayTema,
        home: Scaffold(body: ListView(children: [sobre])),
      ),
    );

    testWidgets('versão mais recente e erro de rede', (tester) async {
      await abrir(tester, SobreApp(buscar: () async => null));
      expect(find.text('Versão instalada: dPay-mobile v$versaoApp'), findsOneWidget);
      await tester.tap(find.text('Verificar atualizações agora'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Você já está na versão mais recente'), findsOneWidget);

      await abrir(tester, SobreApp(key: UniqueKey(), buscar: () async => throw DpayErro('Sem conexão.')));
      await tester.tap(find.text('Verificar atualizações agora'));
      await tester.pumpAndSettle();
      expect(find.text('Sem conexão.'), findsOneWidget);
    });

    testWidgets('versão nova: notas e "Baixar APK" abre o link no navegador', (tester) async {
      Uri? aberto;
      final release = Release(
        versao: '9.0.0',
        notas: '## Novidades na v9.0.0',
        link: Uri.parse('$_base/download/v9.0.0/dPay-mobile-9.0.0.apk'),
      );
      await abrir(
        tester,
        SobreApp(
          buscar: () async => release,
          abrir: (link) async {
            aberto = link;
            return true;
          },
        ),
      );
      await tester.tap(find.text('Verificar atualizações agora'));
      await tester.pumpAndSettle();
      expect(find.text('Nova versão v9.0.0'), findsOneWidget);
      expect(find.textContaining('## Novidades na v9.0.0'), findsOneWidget);
      await tester.tap(find.text('Baixar APK'));
      await tester.pumpAndSettle();
      expect(aberto, release.link);
    });
  });
}
