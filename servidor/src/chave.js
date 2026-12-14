// Formato da chave de ativação do dPay-mobile (o mesmo de lib/shared/ativacao.dart). Veja docs/ATIVACAO.md.
//
// - 16 caracteres do alfabeto Base32 de Crockford (sem I, L, O e U), mostrados como XXXX-XXXX-XXXX-XXXX.
// - Os 16 caracteres são um número N de 80 bits (16 x 5 bits), em base 32, do mais significativo ao menos.
// - N é múltiplo de dois primos ao mesmo tempo: P = 65521 e Q = 65519 (os dois maiores primos de 16 bits),
//   ou seja, N = P x Q x m com m sorteado. Digitar um caractere errado quase nunca mantém essa propriedade
//   (chance de 1 em P x Q, cerca de 4 bilhões), e o app recusa o código antes de ir à rede.
// - A regra só confere o formato: P e Q estão no app. Quem decide se a chave vale é o servidor, que só aceita
//   chaves registradas pelo admin e prende cada uma a um único aparelho.

export const ALFABETO = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
export const PRIMO_P = 65521n;
export const PRIMO_Q = 65519n;
const PRODUTO = PRIMO_P * PRIMO_Q;
const BITS = 80n;
const MAXIMO = (1n << BITS) - 1n;
const M_MINIMO = 1n << 40n; // m grande: a chave não começa com uma fila de zeros
const M_MAXIMO = MAXIMO / PRODUTO;

/** Maiúsculas, sem espaços e hífens; O vira 0 e I/L viram 1 (leitura de Crockford). Não valida. */
export function normalizar(texto) {
  return String(texto).toUpperCase().replace(/[\s-]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1');
}

/** N da chave normalizada, ou null se não tiver 16 caracteres do alfabeto. */
export function numero(chave) {
  if (chave.length !== 16) return null;
  let n = 0n;
  for (const c of chave) {
    const v = ALFABETO.indexOf(c);
    if (v < 0) return null;
    n = (n << 5n) | BigInt(v);
  }
  return n;
}

/** true se [texto] é uma chave no formato: 16 caracteres e N múltiplo de P e de Q (e maior que zero). */
export function valida(texto) {
  const n = numero(normalizar(texto));
  return n !== null && n > 0n && n % PRIMO_P === 0n && n % PRIMO_Q === 0n;
}

export function codificar(n) {
  let s = '';
  for (let i = 0; i < 16; i++) {
    s = ALFABETO[Number(n & 31n)] + s;
    n >>= 5n;
  }
  return s;
}

/** XXXX-XXXX-XXXX-XXXX. */
export function exibir(chave) {
  return normalizar(chave).match(/.{4}/g).join('-');
}

/** Chave nova: m sorteado com crypto.getRandomValues entre 2^40 e o maior que cabe em 80 bits. */
export function gerar() {
  const faixa = M_MAXIMO - M_MINIMO;
  for (;;) {
    const bytes = crypto.getRandomValues(new Uint8Array(8));
    let r = 0n;
    for (const b of bytes) r = (r << 8n) | BigInt(b);
    if (r > faixa) continue; // sem viés de módulo: descarta e sorteia de novo
    return codificar((M_MINIMO + r) * PRODUTO);
  }
}

/** SHA-256 em hex: o servidor guarda só o hash da chave. */
export async function hash(texto) {
  const dados = new TextEncoder().encode(texto);
  const resumo = await crypto.subtle.digest('SHA-256', dados);
  return [...new Uint8Array(resumo)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** O que o servidor assina e o app confere (ECDSA P-256 com SHA-256). */
export function mensagemAtivacao(chave, aparelho) {
  return `dpay-ativacao-v1|${normalizar(chave)}|${aparelho}`;
}
