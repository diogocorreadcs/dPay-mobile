-- Chaves emitidas pelo admin. Só o hash da chave fica aqui (a chave inteira fica com o admin).
CREATE TABLE IF NOT EXISTS chaves (
  hash TEXT PRIMARY KEY,                  -- SHA-256 da chave normalizada (16 caracteres)
  final TEXT NOT NULL,                    -- 4 últimos caracteres, para o admin reconhecer
  nota TEXT NOT NULL DEFAULT '',          -- cliente, pedido...
  criada_em TEXT NOT NULL,
  aparelho TEXT,                          -- SHA-256 do ANDROID_ID + pacote; NULL = ainda livre
  ativada_em TEXT,
  revogada INTEGER NOT NULL DEFAULT 0 CHECK (revogada IN (0, 1))
);
