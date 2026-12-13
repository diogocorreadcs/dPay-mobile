import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../db/backup.dart';
import '../db/database.dart';
import '../theme.dart';
import '../widgets/pagina.dart';

/// Aba Empresa. Por enquanto só a seção de backup (o perfil da empresa chega na Etapa E).
class EmpresaScreen extends StatefulWidget {
  const EmpresaScreen({super.key, required this.db, required this.aoTrocarBanco});
  final Database db;

  /// Recebe a conexão nova depois de uma restauração (ou a reaberta depois de uma falha).
  final ValueChanged<Database> aoTrocarBanco;

  @override
  State<EmpresaScreen> createState() => _EmpresaScreenState();
}

class _EmpresaScreenState extends State<EmpresaScreen> {
  late Future<DateTime?> _ultimo = ultimoBackup(widget.db);
  bool _ocupado = false;

  Future<void> _executar(Future<String?> Function() acao) async {
    setState(() {
      _ocupado = true;
    });
    String? mensagem;
    try {
      mensagem = await acao();
    } catch (e) {
      mensagem = mensagemErro(e);
    }
    if (!mounted) return;
    setState(() {
      _ocupado = false;
      _ultimo = ultimoBackup(widget.db);
    });
    if (mensagem != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensagem)));
  }

  Future<String?> _exportar() async {
    final bytes = await gerarBackup(widget.db);
    final agora = DateTime.now();
    final hora = [agora.hour, agora.minute, agora.second].map((n) => n.toString().padLeft(2, '0')).join();
    final destino = await FilePicker.saveFile(
      fileName: 'dPay-backup-${dataIso(agora)}-$hora.db',
      bytes: bytes,
      dialogTitle: 'Exportar backup dPay',
    );
    if (destino == null) return null;
    await registrarBackup(widget.db);
    return 'Backup exportado com sucesso.';
  }

  Future<String?> _restaurar() async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restaurar backup'),
        content: const Text(
          'Restaurar este backup substituirá os dados atuais. Antes da substituição, '
          'será criado um backup de segurança. Deseja continuar?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restaurar')),
        ],
      ),
    );
    if (confirmado != true) return null;
    final arquivo = await FilePicker.pickFile(dialogTitle: 'Restaurar backup dPay');
    if (arquivo == null) return null;

    final db = widget.db;
    final copia = File(p.join(p.dirname(db.path), 'dpay-restauracao.db'));
    try {
      if ((arquivo.lengthSync() ?? 0) > limiteBackupBytes) throw DpayErro('O backup excede o limite de 50 MB.');
      final saida = copia.openWrite();
      await saida.addStream(arquivo.readAsByteStream());
      await saida.close();
      widget.aoTrocarBanco(await restaurarBackup(db, copia.path));
      return 'Backup restaurado.';
    } catch (_) {
      if (!db.isOpen) widget.aoTrocarBanco(await abrirBanco(db.path)); // a troca falhou e o banco anterior voltou
      rethrow;
    } finally {
      if (await copia.exists()) await copia.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          children: [
            const Cabecalho(
              secao: 'EMPRESA',
              titulo: 'Backup e restauração',
              descricao: 'O arquivo inclui o banco de dados.',
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: corBorda),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FutureBuilder(future: _ultimo, builder: (context, snap) => _status(snap)),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _ocupado ? null : () => _executar(_exportar),
                    child: const Text('Exportar backup'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _ocupado ? null : () => _executar(_restaurar),
                    child: const Text('Restaurar backup'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(AsyncSnapshot<DateTime?> snap) {
    if (snap.hasError) return Text(mensagemErro(snap.error!), style: const TextStyle(color: corErro));
    if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 20);
    final ultimo = snap.data;
    if (ultimo == null) {
      return const Text('Nenhum backup exportado ainda.', style: TextStyle(color: corPendente));
    }
    final dias = DateTime.now().difference(ultimo).inDays;
    final hora = '${ultimo.hour.toString().padLeft(2, '0')}:${ultimo.minute.toString().padLeft(2, '0')}';
    return Text(
      'Último backup exportado em ${dataBr(dataIso(ultimo))} $hora${dias > 30 ? ' · mais de 30 dias' : ''}',
      style: TextStyle(color: dias > 30 ? corPendente : corTextoSecundario),
    );
  }
}
