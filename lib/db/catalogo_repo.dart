import 'package:sqflite/sqflite.dart';

import 'database.dart';
import 'licenca.dart';

/// Serviço ou item padrão (v7) para preencher a descrição e o valor de um recibo novo.
typedef ItemCatalogo = ({int id, String descricao, int valor});

class CatalogoRepo {
  CatalogoRepo(this.db);
  final Database db;

  Future<List<ItemCatalogo>> listar() async {
    final rows = await db.query('catalogo_itens', orderBy: 'descricao COLLATE NOCASE, id');
    return [for (final r in rows) (id: r['id'] as int, descricao: r['descricao'] as String, valor: r['valor'] as int)];
  }

  /// Cria ([id] nulo) ou altera um item. [valor] em centavos.
  Future<void> salvar({int? id, required String descricao, required int valor}) async {
    exigirLicencaAtiva();
    final texto = descricao.trim();
    if (texto.isEmpty) throw DpayErro('Informe a descrição do serviço.');
    if (texto.length > 4000) throw DpayErro('A descrição deve ter até 4.000 caracteres.');
    if (valor <= 0) throw DpayErro('O valor precisa ser maior que zero.');
    if (id == null) {
      await db.insert('catalogo_itens', {'descricao': texto, 'valor': valor, 'criado_em': agoraIso()});
    } else if (await db.update(
          'catalogo_itens',
          {'descricao': texto, 'valor': valor},
          where: 'id = ?',
          whereArgs: [id],
        ) ==
        0) {
      throw DpayErro('Este item não foi encontrado.');
    }
  }

  Future<void> excluir(int id) async {
    exigirLicencaAtiva();
    await db.delete('catalogo_itens', where: 'id = ?', whereArgs: [id]);
  }
}
