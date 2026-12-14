import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../db/database.dart';
import '../db/empresa_repo.dart';
import '../models/empresa.dart';

/// Logo dos PDFs: só a logo cadastrada da empresa. Sem logo (ou com o arquivo sumido) o cabeçalho sai
/// sem imagem; diferente do desktop, a marca do dPay nunca entra no lugar.
Future<Uint8List?> logoDoPdf(EmpresaRepo repo, Empresa empresa) async =>
    repo.imagem(empresa.logo)?.readAsBytes(); // imagem() só devolve arquivo que existe

/// Gera o PDF na hora (nada fica guardado) e abre o menu de compartilhar do Android ou o "Salvar como".
/// Erros (da geração ou do sistema) aparecem num aviso.
Future<void> compartilharOuSalvarPdf(
  BuildContext context, {
  required Future<Uint8List> Function() gerar,
  required String nome,
  required String titulo,
  required bool compartilhar,
  String? assunto,
  String tipo = 'PDF', // 'PDF' ou 'CSV'
}) async {
  final mime = tipo == 'CSV' ? 'text/csv' : 'application/pdf';
  final avisos = ScaffoldMessenger.of(context);
  try {
    final bytes = await gerar();
    if (compartilhar) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: mime)],
          fileNameOverrides: [nome],
          subject: assunto,
        ),
      );
    } else {
      final destino = await FilePicker.saveFile(fileName: nome, bytes: bytes, mimeType: mime, dialogTitle: titulo);
      if (destino != null) avisos.showSnackBar(SnackBar(content: Text('$tipo salvo.')));
    }
  } catch (e) {
    avisos.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
  }
}

/// "Compartilhar PDF" e "Salvar PDF" lado a lado; [gerar] nulo desativa os dois (carregando ou com erro).
class BotoesPdf extends StatefulWidget {
  const BotoesPdf({
    super.key,
    required this.gerar,
    required this.nome,
    required this.titulo,
    this.assunto,
    this.tipo = 'PDF',
  });
  final Future<Uint8List> Function()? gerar;
  final String Function() nome; // calculado no toque, com a hora da geração
  final String titulo; // título do "Salvar como"
  final String? assunto;
  final String tipo; // 'PDF' ou 'CSV': rótulos e tipo do arquivo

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
      tipo: widget.tipo,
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
            child: Text(_gerando ? 'Gerando ${widget.tipo}…' : 'Compartilhar ${widget.tipo}'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: ativo ? () => _pdf(compartilhar: false) : null,
            child: Text('Salvar ${widget.tipo}'),
          ),
        ),
      ],
    );
  }
}
