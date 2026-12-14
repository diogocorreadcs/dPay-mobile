// Servidor de ativação do dPay-mobile (Cloudflare Worker + D1). Veja docs/ATIVACAO.md.
//
// POST /v1/ativar         {chave, aparelho}  -> {assinatura}   (público, usado pelo app)
// GET  /v1/admin/chaves                      -> lista           (admin: Authorization: Bearer ADMIN_TOKEN)
// POST /v1/admin/registrar {chaves: [{chave, nota}]}
// POST /v1/admin/liberar   {chave}  solta o aparelho vinculado (cliente trocou de celular)
// POST /v1/admin/revogar   {chave}  a chave deixa de ativar (o celular já ativado continua funcionando)
//
// Segredos (npx wrangler secret put): ADMIN_TOKEN e CHAVE_PRIVADA (JWK da chave ECDSA P-256).

import { hash, mensagemAtivacao, normalizar, valida } from './chave.js';

const json = (dados, status = 200) =>
  new Response(JSON.stringify(dados), { status, headers: { 'content-type': 'application/json; charset=utf-8' } });

const erro = (codigo, status) => json({ erro: codigo }, status);
const agora = () => new Date().toISOString();

/** O aparelho chega como SHA-256 em hex (o app não envia o ANDROID_ID em si). */
const aparelhoValido = (a) => typeof a === 'string' && /^[0-9a-f]{64}$/.test(a);

async function lerJson(pedido) {
  try {
    const corpo = await pedido.json();
    return corpo && typeof corpo === 'object' ? corpo : null;
  } catch {
    return null;
  }
}

async function assinar(env, mensagem) {
  const chave = await crypto.subtle.importKey(
    'jwk',
    JSON.parse(env.CHAVE_PRIVADA),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
  const assinatura = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    chave,
    new TextEncoder().encode(mensagem),
  );
  return btoa(String.fromCharCode(...new Uint8Array(assinatura))); // r||s, 64 bytes
}

async function ativar(pedido, env) {
  const corpo = await lerJson(pedido);
  if (!corpo || !valida(corpo.chave ?? '') || !aparelhoValido(corpo.aparelho)) return erro('formato', 400);
  const chave = normalizar(corpo.chave);
  const id = await hash(chave);
  // Vincula só se ainda estiver livre: dois aparelhos ao mesmo tempo não ganham os dois.
  await env.DB.prepare(
    'UPDATE chaves SET aparelho = ?, ativada_em = ? WHERE hash = ? AND aparelho IS NULL AND revogada = 0',
  )
    .bind(corpo.aparelho, agora(), id)
    .run();
  const linha = await env.DB.prepare('SELECT aparelho, revogada FROM chaves WHERE hash = ?').bind(id).first();
  if (!linha) return erro('inexistente', 404);
  if (linha.revogada) return erro('revogada', 403);
  // O mesmo aparelho pode ativar de novo (reinstalou o app); outro aparelho, não.
  if (linha.aparelho !== corpo.aparelho) return erro('outro_aparelho', 409);
  return json({ assinatura: await assinar(env, mensagemAtivacao(chave, corpo.aparelho)) });
}

/** Comparação de tempo constante do token do admin. */
function autorizado(pedido, env) {
  const recebido = (pedido.headers.get('authorization') ?? '').replace(/^Bearer /, '');
  const esperado = env.ADMIN_TOKEN ?? '';
  if (!esperado || recebido.length !== esperado.length) return false;
  let diferenca = 0;
  for (let i = 0; i < esperado.length; i++) diferenca |= recebido.charCodeAt(i) ^ esperado.charCodeAt(i);
  return diferenca === 0;
}

async function admin(caminho, pedido, env) {
  if (!autorizado(pedido, env)) return erro('nao_autorizado', 401);
  if (caminho === '/v1/admin/chaves' && pedido.method === 'GET') {
    const { results } = await env.DB.prepare(
      'SELECT final, nota, criada_em, aparelho IS NOT NULL AS ativada, ativada_em, revogada FROM chaves ORDER BY criada_em',
    ).all();
    return json({ chaves: results });
  }
  if (pedido.method !== 'POST') return erro('metodo', 405);
  const corpo = await lerJson(pedido);
  if (!corpo) return erro('formato', 400);

  if (caminho === '/v1/admin/registrar') {
    const lista = Array.isArray(corpo.chaves) ? corpo.chaves : [];
    if (!lista.length || lista.length > 500 || !lista.every((c) => valida(c?.chave ?? ''))) return erro('formato', 400);
    const comandos = [];
    for (const c of lista) {
      const chave = normalizar(c.chave);
      comandos.push(
        env.DB.prepare('INSERT OR IGNORE INTO chaves (hash, final, nota, criada_em) VALUES (?, ?, ?, ?)').bind(
          await hash(chave),
          chave.slice(-4),
          String(c.nota ?? '').slice(0, 200),
          agora(),
        ),
      );
    }
    await env.DB.batch(comandos);
    return json({ registradas: lista.length });
  }

  if (!valida(corpo.chave ?? '')) return erro('formato', 400);
  const id = await hash(normalizar(corpo.chave));
  const sql = {
    '/v1/admin/liberar': 'UPDATE chaves SET aparelho = NULL, ativada_em = NULL WHERE hash = ?',
    '/v1/admin/revogar': 'UPDATE chaves SET revogada = 1 WHERE hash = ?',
  }[caminho];
  if (!sql) return erro('rota', 404);
  const { meta } = await env.DB.prepare(sql).bind(id).run();
  return meta.changes ? json({ ok: true }) : erro('inexistente', 404);
}

export default {
  async fetch(pedido, env) {
    const { pathname } = new URL(pedido.url);
    try {
      if (pathname === '/v1/ativar' && pedido.method === 'POST') return await ativar(pedido, env);
      if (pathname.startsWith('/v1/admin/')) return await admin(pathname, pedido, env);
      return erro('rota', 404);
    } catch (e) {
      console.error(e);
      return erro('interno', 500);
    }
  },
};
