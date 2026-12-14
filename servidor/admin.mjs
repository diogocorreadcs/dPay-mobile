#!/usr/bin/env node
// Ferramenta do admin para as chaves de ativação do dPay-mobile. Veja docs/ATIVACAO.md.
//
//   node admin.mjs configurar --url https://dpay-ativacao.<conta>.workers.dev
//        cria o par de chaves ECDSA e o token do admin, grava em .admin.env (fora do Git), envia os
//        segredos ao Worker e mostra as linhas para o .env do app. Só na primeira vez.
//   node admin.mjs gerar 5 "Marta Lima - pedido 12"   gera, registra no servidor e mostra 5 chaves
//   node admin.mjs listar                             chaves no servidor (só os 4 últimos caracteres)
//   node admin.mjs liberar XXXX-XXXX-XXXX-XXXX        solta o aparelho (cliente trocou de celular)
//   node admin.mjs revogar XXXX-XXXX-XXXX-XXXX        a chave deixa de ativar
//   node admin.mjs conferir XXXX-XXXX-XXXX-XXXX       só o formato (P e Q), sem rede

import { execFileSync } from 'node:child_process';
import { appendFileSync, existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exibir, gerar, normalizar, valida } from './src/chave.js';

const pasta = dirname(fileURLToPath(import.meta.url));
const ARQUIVO = join(pasta, '.admin.env');
const REGISTRO = join(pasta, 'chaves-emitidas.csv');

function lerConfig() {
  if (!existsSync(ARQUIVO)) sair('Rode antes: node admin.mjs configurar --url <endereço do Worker>');
  const config = {};
  for (const linha of readFileSync(ARQUIVO, 'utf8').split(/\r?\n/)) {
    const i = linha.indexOf('=');
    if (i > 0 && !linha.startsWith('#')) config[linha.slice(0, i)] = linha.slice(i + 1);
  }
  return config;
}

function sair(mensagem) {
  console.error(mensagem);
  process.exit(1);
}

async function pedir(caminho, { metodo = 'POST', corpo } = {}) {
  const { URL_ATIVACAO, ADMIN_TOKEN } = lerConfig();
  const resposta = await fetch(`${URL_ATIVACAO}${caminho}`, {
    method: metodo,
    headers: { authorization: `Bearer ${ADMIN_TOKEN}`, 'content-type': 'application/json' },
    body: corpo ? JSON.stringify(corpo) : undefined,
  });
  const dados = await resposta.json().catch(() => ({}));
  if (!resposta.ok) sair(`Servidor respondeu ${resposta.status}: ${dados.erro ?? 'erro'}`);
  return dados;
}

function chaveDoArgumento(texto) {
  if (!texto || !valida(texto)) sair('Chave fora do formato (16 caracteres, múltiplo de 65521 e de 65519).');
  return normalizar(texto);
}

const base64 = (bytes) => Buffer.from(bytes).toString('base64');

async function configurar(argumentos) {
  const url = argumentos[argumentos.indexOf('--url') + 1];
  if (!argumentos.includes('--url') || !/^https:\/\/[^/]+$/.test(url ?? '')) {
    sair('Informe o endereço do Worker: --url https://dpay-ativacao.<conta>.workers.dev');
  }
  if (existsSync(ARQUIVO) && !argumentos.includes('--trocar-chaves')) {
    sair(
      '.admin.env já existe. Trocar o par de chaves invalida TODAS as ativações já feitas (os apps precisam ' +
        'de um APK novo com a chave pública nova). Se é isso mesmo, repita com --trocar-chaves.',
    );
  }
  const par = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
  const privada = JSON.stringify(await crypto.subtle.exportKey('jwk', par.privateKey));
  const publica = base64(await crypto.subtle.exportKey('spki', par.publicKey));
  const token = base64(crypto.getRandomValues(new Uint8Array(32))).replace(/[+/=]/g, '');
  writeFileSync(
    ARQUIVO,
    [
      '# Segredos do admin do dPay (NÃO vai para o Git). Guarde uma cópia num lugar seguro.',
      `URL_ATIVACAO=${url}`,
      `ADMIN_TOKEN=${token}`,
      `CHAVE_PUBLICA=${publica}`,
      `CHAVE_PRIVADA=${privada}`,
      '',
    ].join('\n'),
    { mode: 0o600 },
  );
  for (const [nome, valor] of [
    ['ADMIN_TOKEN', token],
    ['CHAVE_PRIVADA', privada],
  ]) {
    execFileSync('npx', ['wrangler', 'secret', 'put', nome], { cwd: pasta, input: valor, stdio: ['pipe', 'inherit', 'inherit'], shell: true });
  }
  console.log('\nPronto. Acrescente ao .env do app (raiz do dPay-mobile):\n');
  console.log(`DPAY_ATIVACAO_URL=${url}`);
  console.log(`DPAY_ATIVACAO_CHAVE=${publica}`);
}

async function gerarChaves([quantidade = '1', ...nota]) {
  const n = Number(quantidade);
  if (!Number.isInteger(n) || n < 1 || n > 500) sair('Quantidade entre 1 e 500.');
  const texto = nota.join(' ').trim();
  const chaves = Array.from({ length: n }, () => gerar());
  await pedir('/v1/admin/registrar', { corpo: { chaves: chaves.map((chave) => ({ chave, nota: texto })) } });
  if (!existsSync(REGISTRO)) writeFileSync(REGISTRO, 'chave,nota,gerada_em\n');
  const quando = new Date().toISOString();
  for (const chave of chaves) {
    appendFileSync(REGISTRO, `${exibir(chave)},"${texto.replace(/"/g, "'")}",${quando}\n`);
    console.log(exibir(chave));
  }
  console.error(`\n${n} chave(s) registrada(s) no servidor e anotada(s) em chaves-emitidas.csv.`);
}

async function listar() {
  const { chaves } = await pedir('/v1/admin/chaves', { metodo: 'GET' });
  for (const c of chaves) {
    const estado = c.revogada ? 'revogada' : c.ativada ? `ativada em ${c.ativada_em}` : 'livre';
    console.log(`…${c.final}  ${estado.padEnd(36)} ${c.nota}`);
  }
  console.error(`\n${chaves.length} chave(s).`);
}

const [comando, ...resto] = process.argv.slice(2);
switch (comando) {
  case 'configurar':
    await configurar(resto);
    break;
  case 'gerar':
    await gerarChaves(resto);
    break;
  case 'listar':
    await listar();
    break;
  case 'liberar':
  case 'revogar':
    await pedir(`/v1/admin/${comando}`, { corpo: { chave: chaveDoArgumento(resto[0]) } });
    console.log(comando === 'liberar' ? 'Aparelho liberado: a chave pode ser ativada de novo.' : 'Chave revogada.');
    break;
  case 'conferir':
    console.log(valida(resto[0] ?? '') ? `Formato válido: ${exibir(resto[0])}` : 'Formato inválido.');
    break;
  default:
    console.log(readFileSync(fileURLToPath(import.meta.url), 'utf8').split('\n').slice(1, 13).join('\n'));
}
