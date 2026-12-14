import 'dart:convert';
import 'dart:io';

import 'package:dpay_mobile/db/database.dart';
import 'package:dpay_mobile/screens/ativacao_screen.dart';
import 'package:dpay_mobile/shared/ativacao.dart';
import 'package:dpay_mobile/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers.dart';

// Chaves geradas por servidor/src/chave.js: Dart e JS precisam concordar sobre o formato.
const _validas = [
  'JD11-Y0SR-7A8Q-B8E7',
  'Y0A3-CW82-61HV-055J',
  'WDFG-2NZQ-NBQK-HHEY',
  'TAHM-SJGD-B044-PV7V',
  '7W98-57TJ-EJPS-Z8HH',
  '4T4J-89C2-HNP1-A390',
];
const _aparelho = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('formato: 16 caracteres Crockford, múltiplo de 65521 e de 65519', () {
    for (final k in _validas) {
      expect(chaveValida(k), isTrue, reason: k);
      expect(chaveValida(k.toLowerCase().replaceAll('-', ' ')), isTrue, reason: 'minúsculas e espaços');
    }
    expect(chaveValida('Y0A3-CW82-61HV-055K'), isFalse); // um caractere trocado
    expect(chaveValida('Y0A3-CW82-61HV-055'), isFalse); // 15 caracteres
    expect(chaveValida('0000-0000-0000-0000'), isFalse); // zero não vale
    expect(chaveValida('Y0A3-CW82-61HV-05UJ'), isFalse); // U fora do alfabeto
    expect(normalizarChave('yoa3-cw82-6ihv-o55j'), 'Y0A3CW8261HV055J'); // O vira 0, I vira 1
    expect(exibirChave('y0a3cw8261h'), 'Y0A3-CW82-61H');
  });

  group('ativar', () {
    late Directory pasta;
    late bool wifi;
    late (int, Map<String, dynamic>) resposta;
    Map<String, Object?>? enviado;

    setUp(() async {
      pasta = await Directory.systemTemp.createTemp('dpay-ativacao');
      wifi = true;
      resposta = (200, {'assinatura': 'valida'});
      enviado = null;
      urlAtivacao = 'https://ativacao.exemplo';
      chavePublicaAtivacao = 'chave-publica';
      enviarAtivacao = (url, dados) async {
        expect(url.toString(), 'https://ativacao.exemplo/v1/ativar');
        enviado = dados;
        return resposta;
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canalAtivacao, (
        call,
      ) async {
        final args = call.arguments as Map?;
        return switch (call.method) {
          'aparelho' => _aparelho,
          'noWifi' => wifi,
          'verificar' => args!['assinatura'] == 'valida' && (args['mensagem'] as String).endsWith('|$_aparelho'),
          _ => null,
        };
      });
    });
    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canalAtivacao, null);
      await pasta.delete(recursive: true);
    });

    Future<String> erro(String chave) async {
      try {
        await ativar(chave, pasta.path);
      } on DpayErro catch (e) {
        return e.mensagem;
      }
      return 'sem erro';
    }

    test('com Wi-Fi e código livre: grava a ativação, que vale sem rede', () async {
      expect(await ativacaoValida(pasta.path), isFalse);
      await ativar('jd11 y0sr 7a8q b8e7', pasta.path);
      expect(enviado, {'chave': 'JD11Y0SR7A8QB8E7', 'aparelho': _aparelho});
      expect(await ativacaoValida(pasta.path), isTrue);

      // Arquivo copiado de outro aparelho ou adulterado não vale.
      final arquivo = File(p.join(pasta.path, 'ativacao.json'));
      final dados = jsonDecode(arquivo.readAsStringSync()) as Map<String, dynamic>;
      arquivo.writeAsStringSync(jsonEncode({...dados, 'aparelho': 'b' * 64}));
      expect(await ativacaoValida(pasta.path), isFalse);
      arquivo.writeAsStringSync(jsonEncode({...dados, 'assinatura': 'falsa'}));
      expect(await ativacaoValida(pasta.path), isFalse);
      arquivo.writeAsStringSync('lixo');
      expect(await ativacaoValida(pasta.path), isFalse);
    });

    test('recusas: formato, sem Wi-Fi, outro aparelho, inexistente, revogada, rede e assinatura', () async {
      expect(await erro('Y0A3-CW82-61HV-055K'), erroFormatoChave);
      expect(enviado, isNull); // formato errado nem vai à rede

      wifi = false;
      expect(await erro(_validas.first), contains('Wi-Fi'));
      expect(enviado, isNull);
      wifi = true;

      resposta = (409, {'erro': 'outro_aparelho'});
      expect(await erro(_validas.first), contains('outro aparelho'));
      resposta = (404, {'erro': 'inexistente'});
      expect(await erro(_validas.first), contains('não existe'));
      resposta = (403, {'erro': 'revogada'});
      expect(await erro(_validas.first), contains('cancelado'));
      resposta = (200, {'assinatura': 'falsa'});
      expect(await erro(_validas.first), contains('não confere'));
      enviarAtivacao = (_, _) async => throw const SocketException('sem rede');
      expect(await erro(_validas.first), contains('servidor de ativação'));

      urlAtivacao = '';
      expect(await erro(_validas.first), contains('não está configurada'));
      expect(await ativacaoValida(pasta.path), isFalse); // nada foi gravado
    });

    testWidgets('tela: só o código e a ajuda; sem Wi-Fi mostra o aviso; ativa e libera o app', (tester) async {
      telaAlta(tester);
      var ativado = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: dpayTema,
          home: AtivacaoScreen(pasta: pasta.path, aoAtivar: () => ativado++),
        ),
      );
      expect(find.text('Insira o código do aplicativo:'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await tester.tap(find.byTooltip('Ajuda'));
      await tester.pumpAndSettle();
      expect(find.textContaining('o administrador envia para você um código'), findsOneWidget);
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'jd11y0sr7a8qb8e7');
      await tester.pump();
      expect(find.text('JD11-Y0SR-7A8Q-B8E7'), findsOneWidget); // máscara

      wifi = false;
      await tester.tap(find.text('Ativar'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.textContaining('Conecte o celular a uma rede Wi-Fi'), findsOneWidget);
      expect(ativado, 0);

      wifi = true;
      await tester.tap(find.text('Ativar'));
      // A gravação do arquivo roda fora do relógio falso do teste.
      for (var i = 0; i < 40 && ativado == 0; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      expect(ativado, 1);
    });
  });
}
