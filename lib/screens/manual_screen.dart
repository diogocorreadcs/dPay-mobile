import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/atualizacao.dart';
import '../shared/manual_pdf.dart';
import '../theme.dart';
import '../widgets/pdf_acoes.dart';

/// Renderizador de PDF nativo (PdfRenderer em MainActivity.kt).
const canalPdf = MethodChannel('dpay/pdf');

/// Manual do usuário: gera o PDF, mostra uma página por vez (deslizar ou setas) com zoom de pinça.
class ManualScreen extends StatefulWidget {
  const ManualScreen({super.key});

  @override
  State<ManualScreen> createState() => _ManualScreenState();
}

class _ManualScreenState extends State<ManualScreen> {
  late final Future<int> _paginas = _abrir();
  final _paginador = PageController();
  final _imagens = <int, Future<Uint8List>>{};
  int _atual = 0;
  bool _ampliado = false;

  Future<int> _abrir() async => (await canalPdf.invokeMethod<int>('abrir', await gerarManualPdf()))!;

  Future<Uint8List> _pagina(int indice, int largura) => _imagens[indice] ??= canalPdf
      .invokeMethod<Uint8List>('pagina', {'indice': indice, 'largura': largura})
      .then((png) => png!);

  @override
  void dispose() {
    _paginador.dispose();
    canalPdf.invokeMethod<void>('fechar');
    super.dispose();
  }

  void _irPara(int indice) =>
      _paginador.animateToPage(indice, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    // Nitidez para o zoom máximo de 4x sem estourar a memória: 2x a largura da tela em pixels, até 2400.
    final largura = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context) * 2)
        .clamp(800, 2400)
        .round();
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Manual do usuário'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
              label: const Text('Fechar'),
            ),
          ),
        ],
      ),
      body: FutureBuilder<int>(
        future: _paginas,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text('Não foi possível abrir o manual.', style: TextStyle(color: corErro)),
            );
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final total = snap.data!;
          return Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _paginador,
                  // Com zoom, o arrasto move a página ampliada em vez de trocar de página.
                  physics: _ampliado ? const NeverScrollableScrollPhysics() : null,
                  itemCount: total,
                  onPageChanged: (i) => setState(() {
                    _atual = i;
                    _ampliado = false;
                  }),
                  itemBuilder: (context, i) => _Pagina(
                    imagem: _pagina(i, largura),
                    numero: i + 1,
                    aoAmpliar: (ampliado) {
                      if (ampliado != _ampliado) {
                        setState(() {
                          _ampliado = ampliado;
                        });
                      }
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Página anterior',
                      onPressed: _atual > 0 ? () => _irPara(_atual - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        'Página ${_atual + 1} de $total · pince para ampliar',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: corTextoSecundario, fontFeatures: numerosTabulares),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Próxima página',
                      onPressed: _atual < total - 1 ? () => _irPara(_atual + 1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
              // Salvar (Downloads ou outra pasta, pelo "Salvar como") e compartilhar pelo menu do Android.
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: BotoesPdf(
                  gerar: gerarManualPdf,
                  nome: () => 'dPay-manual-v$versaoApp.pdf',
                  titulo: 'Salvar manual do dPay',
                  assunto: 'Manual do dPay-mobile',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Pagina extends StatefulWidget {
  const _Pagina({required this.imagem, required this.numero, required this.aoAmpliar});
  final Future<Uint8List> imagem;
  final int numero;
  final ValueChanged<bool> aoAmpliar;

  @override
  State<_Pagina> createState() => _PaginaState();
}

class _PaginaState extends State<_Pagina> {
  final _zoom = TransformationController();

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: widget.imagem,
      builder: (context, snap) {
        if (snap.hasError) return const Center(child: Text('Não foi possível mostrar esta página.'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        return InteractiveViewer(
          transformationController: _zoom,
          maxScale: 4,
          onInteractionEnd: (_) => widget.aoAmpliar(_zoom.value.getMaxScaleOnAxis() > 1.01),
          child: Center(
            child: Container(
              margin: const EdgeInsets.all(12),
              decoration: BoxDecoration(border: Border.all(color: corBorda)),
              child: Image.memory(
                snap.data!,
                semanticLabel: 'Página ${widget.numero} do manual',
                gaplessPlayback: true,
              ),
            ),
          ),
        );
      },
    );
  }
}
