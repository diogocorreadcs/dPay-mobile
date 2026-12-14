import 'dart:developer' show log;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Erro de regra de negócio com mensagem pronta para mostrar na tela.
class DpayErro implements Exception {
  DpayErro(this.mensagem);
  final String mensagem;

  @override
  String toString() => mensagem;
}

/// Texto para a tela: a mensagem do DpayErro ou uma genérica para falha inesperada (registrada no log).
String mensagemErro(Object e) {
  if (e is DpayErro) return e.mensagem;
  log('Erro inesperado', error: e, name: 'dpay');
  return 'Não foi possível concluir a operação. Tente novamente.';
}

// Índice 0 = v1, 1 = v2... Nunca edite uma versão já instalada: acrescente a próxima.
const _migracoes = <List<String>>[
  [
    '''CREATE TABLE clientes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nome TEXT NOT NULL CHECK (length(trim(nome)) > 0),
      cpf TEXT NOT NULL DEFAULT '',
      telefone TEXT NOT NULL DEFAULT '',
      endereco TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''',
    '''CREATE TABLE recibos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      cliente_id INTEGER NOT NULL REFERENCES clientes(id) ON DELETE RESTRICT,
      descricao TEXT NOT NULL CHECK (length(trim(descricao)) > 0),
      valor_total INTEGER NOT NULL CHECK (valor_total > 0),
      criado_em TEXT NOT NULL
    )''',
    '''CREATE TABLE recibo_pagamentos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      recibo_id INTEGER NOT NULL REFERENCES recibos(id) ON DELETE CASCADE,
      data_pagamento TEXT NOT NULL
        CHECK (data_pagamento GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
      valor INTEGER NOT NULL CHECK (valor > 0),
      forma_pagamento TEXT NOT NULL CHECK (forma_pagamento IN
        ('Pix', 'Dinheiro', 'Cheque', 'Cartão de Débito', 'Cartão de Crédito'))
    )''',
    'CREATE INDEX idx_recibos_cliente ON recibos(cliente_id)',
    'CREATE INDEX idx_pagamentos_recibo ON recibo_pagamentos(recibo_id)',
  ],
  // v2: nota fiscal e referência da parcela (mesmos nomes e CHECKs do desktop). Nulos nos recibos da v1.
  [
    'ALTER TABLE recibos ADD COLUMN nota_fiscal_emitida INTEGER NOT NULL DEFAULT 0 CHECK (nota_fiscal_emitida IN (0, 1))',
    "ALTER TABLE recibos ADD COLUMN parcela_artigo TEXT CHECK (parcela_artigo IN ('do', 'da'))",
    'ALTER TABLE recibos ADD COLUMN parcela_nome_aluno TEXT',
    'ALTER TABLE recibos ADD COLUMN parcela_mes INTEGER CHECK (parcela_mes BETWEEN 1 AND 12)',
    'ALTER TABLE recibos ADD COLUMN parcela_ano INTEGER CHECK (parcela_ano BETWEEN 1900 AND 9999)',
  ],
  // v3: perfil da empresa em linha única (mesmo schema do desktop). Imagens guardam só o nome do arquivo em media/.
  [
    '''CREATE TABLE empresa (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      nome_fantasia TEXT NOT NULL DEFAULT '',
      razao_social TEXT NOT NULL DEFAULT '',
      cnpj TEXT NOT NULL DEFAULT '',
      telefone TEXT NOT NULL DEFAULT '',
      logo_path TEXT,
      assinatura_empresa_path TEXT,
      updated_at TEXT NOT NULL
    )''',
    "INSERT INTO empresa (id, updated_at) VALUES (1, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))",
  ],
  // v4: assinaturas do recibo (mesmos nomes e CHECKs do desktop). Datas em 'YYYY-MM-DD HH:MM:SS' local.
  [
    "ALTER TABLE recibos ADD COLUMN status_assinatura TEXT NOT NULL DEFAULT 'PENDENTE' "
        "CHECK (status_assinatura IN ('PENDENTE', 'ASSINADO'))",
    'ALTER TABLE recibos ADD COLUMN assinado_em TEXT',
    'ALTER TABLE recibos ADD COLUMN assinatura_cliente_path TEXT',
    'ALTER TABLE recibos ADD COLUMN empresa_assinou INTEGER NOT NULL DEFAULT 0 CHECK (empresa_assinou IN (0, 1))',
    'ALTER TABLE recibos ADD COLUMN empresa_assinada_em TEXT',
  ],
  // v5: licença em linha única. Fica no banco para ir junto no backup (veja lib/db/licenca.dart).
  [
    '''CREATE TABLE licenca (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      teste_iniciado_em TEXT,
      teste_ultimo_acesso TEXT,
      migracao_decidida_em TEXT
    )''',
    'INSERT INTO licenca (id) VALUES (1)',
  ],
  // v6: só índices (nenhum dado muda). Lista de recibos já na ordem, soma dos pagamentos lida só do
  // índice e clientes por nome; o índice antigo de pagamentos é prefixo do novo.
  [
    'CREATE INDEX idx_recibos_criado ON recibos(criado_em DESC, id DESC)',
    'CREATE INDEX idx_pagamentos_recibo_valor ON recibo_pagamentos(recibo_id, valor)',
    'DROP INDEX IF EXISTS idx_pagamentos_recibo',
    'CREATE INDEX idx_clientes_nome ON clientes(nome COLLATE NOCASE, id)',
  ],
  // v7 (v1.2.0): observação nos pagamentos, recibo recorrente mensal, dados de pagamento (Pix) da
  // empresa e catálogo de serviços. Só acréscimos com padrão: nenhum dado existente muda.
  [
    "ALTER TABLE recibo_pagamentos ADD COLUMN observacao TEXT NOT NULL DEFAULT ''",
    'ALTER TABLE recibos ADD COLUMN recorrente INTEGER NOT NULL DEFAULT 0 CHECK (recorrente IN (0, 1))',
    "ALTER TABLE empresa ADD COLUMN pix TEXT NOT NULL DEFAULT ''",
    '''CREATE TABLE catalogo_itens (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      descricao TEXT NOT NULL CHECK (length(trim(descricao)) > 0),
      valor INTEGER NOT NULL CHECK (valor > 0),
      criado_em TEXT NOT NULL
    )''',
  ],
];

/// Versão do schema deste app (o PRAGMA user_version de um banco atualizado).
int get versaoDoBanco => _migracoes.length;

/// Abre (ou cria) o banco. Chame uma vez no main() e reutilize a conexão.
/// [caminho] e [versao] só são passados nos testes (banco em memória, teste de migração).
Future<Database> abrirBanco([String? caminho, int? versao]) async {
  caminho ??= p.join(await getDatabasesPath(), 'dpay.db');
  return openDatabase(
    caminho,
    version: versao ?? _migracoes.length, // vira o PRAGMA user_version
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, versao) => _migrar(db, 0, versao),
    onUpgrade: _migrar, // o sqflite já roda onCreate/onUpgrade dentro de uma transação
  );
}

Future<void> _migrar(Database db, int de, int para) async {
  for (var v = de; v < para; v++) {
    for (final sql in _migracoes[v]) {
      await db.execute(sql);
    }
  }
}

String agoraIso() => DateTime.now().toUtc().toIso8601String();

/// DateTime -> 'YYYY-MM-DD' (data local, sem hora).
String dataIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 'YYYY-MM-DD' -> 'DD/MM/YYYY'.
String dataBr(String iso) {
  final partes = iso.split('-');
  return '${partes[2]}/${partes[1]}/${partes[0]}';
}
