import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/empresa.dart';
import '../shared/validation.dart';
import 'database.dart';
import 'licenca.dart';

const limiteImagemBytes = 5 * 1024 * 1024;
const prefixoLogo = 'logo';
const prefixoAssinatura = 'assinatura-empresa';
const _extensoes = {'png', 'jpg', 'jpeg', 'webp'};

/// Porte do companyRepository e do mediaService do desktop.
class EmpresaRepo {
  EmpresaRepo(this.db);
  final Database db;

  /// Imagens ficam ao lado do banco, no armazenamento interno do app (e entram no backup).
  String get pastaMidia => p.join(p.dirname(db.path), 'media');

  Future<Empresa> obter() async {
    final rows = await db.query('empresa', where: 'id = 1');
    if (rows.isEmpty) throw DpayErro('O perfil da empresa não foi inicializado.');
    return Empresa.fromMap(rows.first);
  }

  /// [logo] e [assinatura] são nomes devolvidos por [guardarImagem]. As imagens da empresa
  /// que deixam de ser usadas (trocadas, ou escolhidas e não salvas) são apagadas.
  Future<void> salvar({
    required String nome,
    String razaoSocial = '',
    String cnpj = '',
    String telefone = '',
    String? pix,
    String? logo,
    String? assinatura,
  }) async {
    exigirLicencaAtiva();
    if (nome.trim().isEmpty) throw DpayErro('Informe o nome da empresa.');
    if ((pix?.trim().length ?? 0) > 300) throw DpayErro('Os dados de pagamento devem ter até 300 caracteres.');
    final cnpjDigitos = digitsOnly(cnpj);
    if (cnpjDigitos.isNotEmpty && !isValidCnpj(cnpjDigitos)) throw DpayErro('Informe um CNPJ válido.');
    if ((logo != null && imagem(logo) == null) || (assinatura != null && imagem(assinatura) == null)) {
      throw DpayErro('O arquivo local de mídia não foi encontrado.');
    }
    await db.update('empresa', {
      'nome_fantasia': nome.trim(),
      'razao_social': razaoSocial.trim(),
      'cnpj': cnpjDigitos,
      'telefone': digitsOnly(telefone),
      if (pix != null) 'pix': pix.trim(),
      'logo_path': logo,
      'assinatura_empresa_path': assinatura,
      'updated_at': agoraIso(),
    }, where: 'id = 1');
    await _apagarImagensSemUso({logo, assinatura});
  }

  /// Grava a imagem em media/ e devolve o nome do arquivo. PNG, JPG ou WebP de até 5 MB.
  Future<String> guardarImagem(String prefixo, String extensao, Uint8List bytes) async {
    exigirLicencaAtiva();
    final ext = extensao.toLowerCase();
    if (!_extensoes.contains(ext) || bytes.isEmpty || bytes.length > limiteImagemBytes) {
      throw DpayErro('Escolha uma imagem PNG, JPG ou WebP de até 5 MB.');
    }
    final nome = '$prefixo-${DateTime.now().microsecondsSinceEpoch}.$ext';
    await Directory(pastaMidia).create(recursive: true);
    await File(p.join(pastaMidia, nome)).writeAsBytes(bytes, flush: true);
    return nome;
  }

  /// O arquivo de uma imagem guardada, ou null se não existir. Recusa nomes com pasta ("..", "/").
  File? imagem(String? nome) {
    if (nome == null || nome.startsWith('.') || p.basename(nome) != nome) return null;
    final arquivo = File(p.join(pastaMidia, nome));
    return arquivo.existsSync() ? arquivo : null;
  }

  Future<void> _apagarImagensSemUso(Set<String?> emUso) async {
    final pasta = Directory(pastaMidia);
    if (!await pasta.exists()) return;
    await for (final item in pasta.list()) {
      final nome = p.basename(item.path);
      final daEmpresa = nome.startsWith('$prefixoLogo-') || nome.startsWith('$prefixoAssinatura-');
      if (item is File && daEmpresa && !emUso.contains(nome)) await item.delete();
    }
  }
}
