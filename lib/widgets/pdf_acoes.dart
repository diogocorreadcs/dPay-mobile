import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../models/empresa.dart';

/// Logo dos PDFs: a da empresa ou, sem logo cadastrada (ou com o arquivo sumido), a marca do dPay,
/// como o receiptPdfService do desktop.
Future<Uint8List> logoDoPdf(EmpresaRepo repo, Empresa empresa) async {
  final arquivo = repo.imagem(empresa.logo);
  if (arquivo != null) return arquivo.readAsBytes(); // imagem() só devolve arquivo que existe
  return (await rootBundle.load('assets/dpay-logo.png')).buffer.asUint8List();
}

/// Gera o PDF na hora (nada fica guardado) e abre o menu de compartilhar do Android ou o "Salvar como".
/// Erros (da geração ou do sistema) aparecem num aviso.
Future<void> compartilharOuSalvarPdf(
  BuildContext context, {
  required Future<Uint8List> Function() gerar,
  required String nome,
  required String titulo,
  required bool compartilhar,
  String? assunto,
}) async {
  final avisos = ScaffoldMessenger.of(context);
  try {
    final bytes = await gerar();
    if (compartilhar) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
          fileNameOverrides: [nome],
          subject: assunto,
        ),
      );
    } else {
      final destino = await FilePicker.saveFile(
        fileName: nome,
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: titulo,
      );
      if (destino != null) avisos.showSnackBar(const SnackBar(content: Text('PDF salvo.')));
    }
  } catch (e) {
    avisos.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
  }
}

/// "Compartilhar PDF" e "Salvar PDF" lado a lado; [gerar] nulo desativa os dois (carregando ou com erro).
class BotoesPdf extends StatefulWidget {
  const BotoesPdf({super.key, required this.gerar, required this.nome, required this.titulo, this.assunto});
  final Future<Uint8List> Function()? gerar;
  final String Function() nome; // calculado no toque, com a hora da geração
  final String titulo; // título do "Salvar como"
  final String? assunto;

  @override
  State<BotoesPdf> createState() => _BotoesPdfState();
}

class _BotoesPdfState extends State<BotoesPdf> {
  bool _gerando = false;

  Future<void> _pdf({required bool compartilhar}) async {
    setState(() {
      _gerando = true;
    });
    await compartilharOuSalvarPdf(
      context,
      gerar: widget.gerar!,
      nome: widget.nome(),
      titulo: widget.titulo,
      compartilhar: compartilhar,
      assunto: widget.assunto,
    );
    if (mounted) {
      setState(() {
        _gerando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ativo = widget.gerar != null && !_gerando;
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            onPressed: ativo ? () => _pdf(compartilhar: true) : null,
            child: Text(_gerando ? 'Gerando PDF…' : 'Compartilhar PDF'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: ativo ? () => _pdf(compartilhar: false) : null,
            child: const Text('Salvar PDF'),
          ),
        ),
      ],
    );
  }
}
