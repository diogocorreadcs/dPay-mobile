import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

const _largura = 720; // mesmo canvas do desktop (720x160)
const _altura = 160;

/// Traços de uma assinatura desenhada com o dedo, guardados de 0 a 1 para desenhar em qualquer
/// tamanho (na tela ou no PNG 720x160).
class AssinaturaDesenhada extends ChangeNotifier {
  final _tracos = <List<Offset>>[];

  bool get vazia => _tracos.isEmpty;

  void limpar() {
    _tracos.clear();
    notifyListeners();
  }

  /// Remove o último traço.
  void desfazer() {
    if (_tracos.isEmpty) return;
    _tracos.removeLast();
    notifyListeners();
  }

  void _comecar(Offset ponto) {
    _tracos.add([ponto]);
    notifyListeners();
  }

  void _continuar(Offset ponto) {
    if (_tracos.isEmpty) return;
    _tracos.last.add(ponto);
    notifyListeners();
  }

  /// PNG 720x160 com fundo transparente, como o toDataURL do desktop.
  Future<Uint8List> png() async {
    final gravador = ui.PictureRecorder();
    _Pintura(this).paint(Canvas(gravador), Size(_largura.toDouble(), _altura.toDouble()));
    final imagem = await gravador.endRecording().toImage(_largura, _altura);
    try {
      final dados = await imagem.toByteData(format: ui.ImageByteFormat.png);
      return dados!.buffer.asUint8List();
    } finally {
      imagem.dispose();
    }
  }
}

/// Área para desenhar a [assinatura]. [aoTravarRolagem] recebe true enquanto o dedo está na área,
/// para a tela travar a rolagem e o traço não virar rolagem.
class AreaAssinatura extends StatelessWidget {
  const AreaAssinatura({super.key, required this.assinatura, required this.descricao, this.aoTravarRolagem});
  final AssinaturaDesenhada assinatura;
  final String descricao;
  final ValueChanged<bool>? aoTravarRolagem;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: _largura / _altura,
      child: LayoutBuilder(
        builder: (context, area) {
          Offset relativo(Offset o) => Offset((o.dx / area.maxWidth).clamp(0, 1), (o.dy / area.maxHeight).clamp(0, 1));
          return Semantics(
            label: descricao,
            child: Listener(
              onPointerDown: (e) {
                aoTravarRolagem?.call(true);
                assinatura._comecar(relativo(e.localPosition));
              },
              onPointerMove: (e) => assinatura._continuar(relativo(e.localPosition)),
              onPointerUp: (_) => aoTravarRolagem?.call(false),
              onPointerCancel: (_) => aoTravarRolagem?.call(false),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: corCanvas,
                  border: Border.all(color: corBorda),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: CustomPaint(painter: _Pintura(assinatura), size: Size.infinite),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Pintura extends CustomPainter {
  _Pintura(this.assinatura) : super(repaint: assinatura);
  final AssinaturaDesenhada assinatura;

  @override
  void paint(Canvas canvas, Size size) {
    final pincel = Paint()
      ..color = corTexto
      ..strokeWidth = size.width * 4.5 / _largura
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final traco in assinatura._tracos) {
      final pontos = [for (final o in traco) Offset(o.dx * size.width, o.dy * size.height)];
      if (pontos.length == 1) {
        canvas.drawPoints(ui.PointMode.points, pontos, pincel);
        continue;
      }
      final caminho = Path()..moveTo(pontos.first.dx, pontos.first.dy);
      for (final ponto in pontos.skip(1)) {
        caminho.lineTo(ponto.dx, ponto.dy);
      }
      canvas.drawPath(caminho, pincel);
    }
  }

  @override
  bool shouldRepaint(_Pintura antiga) => antiga.assinatura != assinatura;
}

/// Desfazer, Limpar e Tela cheia, acima da área de desenho.
class AcoesAssinatura extends StatelessWidget {
  const AcoesAssinatura({super.key, required this.assinatura, required this.descricao});
  final AssinaturaDesenhada assinatura;
  final String descricao;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: assinatura,
      builder: (context, _) => Wrap(
        alignment: WrapAlignment.end,
        children: [
          TextButton(onPressed: assinatura.vazia ? null : assinatura.desfazer, child: const Text('Desfazer')),
          TextButton(onPressed: assinatura.vazia ? null : assinatura.limpar, child: const Text('Limpar')),
          TextButton(
            onPressed: () => assinarEmTelaCheia(context, assinatura, descricao),
            child: const Text('Assinar em tela cheia'),
          ),
        ],
      ),
    );
  }
}

/// Área grande na horizontal; os traços vão para a mesma [assinatura] da tela de origem.
Future<void> assinarEmTelaCheia(BuildContext context, AssinaturaDesenhada assinatura, String descricao) async {
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  try {
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Assinatura'),
            actions: [
              ListenableBuilder(
                listenable: assinatura,
                builder: (context, _) => Row(
                  children: [
                    TextButton(onPressed: assinatura.vazia ? null : assinatura.desfazer, child: const Text('Desfazer')),
                    TextButton(onPressed: assinatura.vazia ? null : assinatura.limpar, child: const Text('Limpar')),
                  ],
                ),
              ),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Concluir')),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: AreaAssinatura(assinatura: assinatura, descricao: descricao),
              ),
            ),
          ),
        ),
      ),
    );
  } finally {
    await SystemChrome.setPreferredOrientations([]); // volta ao padrão do app
  }
}
