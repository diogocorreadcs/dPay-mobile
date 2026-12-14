# Ativação por código (v1.1.1)

Só o **app oficial** pede código. O de teste (`--dart-define=DPAY_TESTE=true`) não tem tela de código e continua livre por 7 dias.

## O que o usuário vê

O app oficial sem ativação mostra só **"Insira o código do aplicativo:"**, o campo `XXXX-XXXX-XXXX-XXXX`, o botão **Ativar** e o botão de ajuda **?**. A ajuda explica que o administrador envia o código ao realizar a compra. Nenhuma outra tela fica acessível. Os dados de uma versão anterior continuam no banco e reaparecem assim que o app é ativado.

Para ativar, o celular precisa estar no **Wi-Fi**. Em dados móveis ou sem rede, o app avisa: "Conecte o celular a uma rede Wi-Fi para ativar…". Depois de ativado, o app funciona sem internet.

## Formato do código (16 caracteres, múltiplo de dois primos)

| Item | Regra |
| --- | --- |
| Alfabeto | Base32 de Crockford: `0123456789ABCDEFGHJKMNPQRSTVWXYZ` (sem I, L, O e U) |
| Tamanho | 16 caracteres, mostrados como `XXXX-XXXX-XXXX-XXXX` |
| Número | Os 16 caracteres formam um número **N** de 80 bits (16 × 5 bits, base 32, do mais significativo ao menos) |
| Primos | **P = 65521** e **Q = 65519**, os dois maiores primos de 16 bits |
| Regra | `N > 0`, `N mod P = 0` **e** `N mod Q = 0`; ou seja, N = P × Q × m |
| Geração | `m` sorteado com `crypto.getRandomValues`, uniforme entre 2⁴⁰ e ⌊(2⁸⁰ − 1) / (P × Q)⌋, sem viés de módulo |
| Leitura | Maiúsculas e minúsculas, espaços e hífens são aceitos; `O` vira `0` e `I`/`L` viram `1` |

Exemplo: `Y0A3-CW82-61HV-055J` é válida; `Y0A3-CW82-61HV-055K` (último caractere trocado) não é.

Para que serve a regra: um código digitado errado quase nunca continua múltiplo de P e Q (a chance é de 1 em P × Q, cerca de 4,3 bilhões). O app recusa um erro de digitação na hora, sem ir à rede. Com um `m` de cerca de 48 bits, há uns 2⁴⁸ códigos possíveis, o que torna inviável adivinhar um que o admin tenha registrado.

**A regra não é o que protege a venda.** P e Q estão dentro do APK, e qualquer um que o descompile consegue produzir códigos no formato. O que decide se um código vale é o servidor.

O formato está implementado em dois lugares que precisam concordar: `servidor/src/chave.js` (usado pelo Worker e pelo gerador) e `lib/shared/ativacao.dart` (usado pelo app). `test/ativacao_test.dart` confere no app códigos gerados pelo JS.

## Arquitetura: como o uso único por aparelho é garantido

```
App oficial ──(Wi-Fi, HTTPS)──► Cloudflare Worker (servidor/src/index.js) ──► D1 (tabela chaves)
     ▲                                     │
     └──────── assinatura ECDSA ◄──────────┘
```

1. **Registro.** O admin gera códigos com `node admin.mjs gerar`. O gerador registra no D1 só o **SHA-256** de cada código, com os 4 últimos caracteres e uma nota. O código inteiro fica apenas com o admin, em `servidor/chaves-emitidas.csv`, fora do Git.
2. **Identidade do aparelho.** O app calcula `SHA-256(ANDROID_ID + "|" + pacote)` (`Ativacao.kt`). O ANDROID_ID não muda ao reinstalar o app (com a mesma assinatura do APK) e muda após uma restauração de fábrica. O valor cru nunca sai do celular.
3. **Ativação.** O app confere o formato e o Wi-Fi, então envia `POST /v1/ativar {chave, aparelho}`. O Worker faz um único `UPDATE … SET aparelho = ? WHERE hash = ? AND aparelho IS NULL AND revogada = 0`. Por ser atômico, se dois celulares tentarem o mesmo código ao mesmo tempo, só um vence. Depois o Worker relê a linha:
   - código inexistente → 404 `inexistente`;
   - revogado → 403 `revogada`;
   - preso a **outro** aparelho → 409 `outro_aparelho` ("Este código já foi ativado em outro aparelho");
   - preso a **este** aparelho → 200 com a assinatura. Reinstalar o app ou limpar os dados não gasta o código.
4. **Prova offline.** O Worker assina `dpay-ativacao-v1|CODIGO|aparelho` com uma chave privada **ECDSA P-256**, que fica só no Worker, como segredo. O app guarda `{chave, aparelho, assinatura}` em `ativacao.json`, na pasta do banco (fora do backup). Em toda abertura, o app confere, **sem rede**, que o aparelho é o mesmo e que a assinatura vale para a chave pública embutida no APK. Por isso copiar o `ativacao.json` para outro celular não funciona (o aparelho é outro), e editá-lo quebra a assinatura.
5. **Atualização por cima.** O `ativacao.json` e o banco ficam na pasta de dados do app, que a instalação por cima preserva. Quem vem da v1.1.0 vê a tela de código uma única vez; os dados continuam lá.

### Limites (o que isto não impede)

- Um APK modificado (com a verificação removida ou uma chave pública trocada) roda sem código. Isso vale para qualquer verificação feita dentro do app. Dificultar exige ofuscação ou Play Integrity, que o dPay distribuído por APK não tem.
- A restauração de fábrica gera outro ANDROID_ID. O cliente precisa que o admin **libere** o código.
- Sem a internet do Worker, ninguém ativa (quem já ativou continua usando normalmente).

## Admin: configurar uma vez

Precisa de Node 20 ou mais novo e de uma conta gratuita na Cloudflare.

```bash
cd servidor
npx wrangler login                                   # abre o navegador
npx wrangler d1 create dpay-ativacao                 # copie o database_id para wrangler.toml
npx wrangler d1 execute dpay-ativacao --remote --file schema.sql
npx wrangler deploy                                  # mostra a URL https://dpay-ativacao.<conta>.workers.dev
node admin.mjs configurar --url https://dpay-ativacao.<conta>.workers.dev
```

O `configurar`:

- cria o par ECDSA e o token do admin;
- grava tudo em `servidor/.admin.env` (fora do Git; **guarde uma cópia segura**);
- envia `ADMIN_TOKEN` e `CHAVE_PRIVADA` ao Worker como segredos;
- imprime as linhas `DPAY_ATIVACAO_URL` e `DPAY_ATIVACAO_CHAVE` para o `.env` do app.

Depois, gere o APK oficial com `--dart-define-from-file=.env`.

Trocar o par de chaves (`configurar --trocar-chaves`) invalida **todas** as ativações. Os apps precisam de um APK novo com a chave pública nova.

## Admin: dia a dia

```bash
cd servidor
node admin.mjs gerar 1 "Marta Lima - pedido 12"   # gera, registra no servidor e mostra o código
node admin.mjs gerar 10 "lote dezembro"           # vários de uma vez (até 500)
node admin.mjs listar                             # …final  livre / ativada em <data> / revogada  nota
node admin.mjs liberar XXXX-XXXX-XXXX-XXXX        # cliente trocou de celular: o código pode ser ativado de novo
node admin.mjs revogar XXXX-XXXX-XXXX-XXXX        # o código deixa de ativar (quem já ativou continua)
node admin.mjs conferir XXXX-XXXX-XXXX-XXXX       # só o formato, sem rede
```

Envie o código ao cliente pelo WhatsApp depois da compra.

## Rotas do Worker

| Rota | Quem usa | Corpo | Respostas |
| --- | --- | --- | --- |
| `POST /v1/ativar` | app | `{chave, aparelho}` (aparelho = 64 hex) | 200 `{assinatura}` · 400 `formato` · 404 `inexistente` · 403 `revogada` · 409 `outro_aparelho` |
| `GET /v1/admin/chaves` | admin | — | `{chaves: [{final, nota, criada_em, ativada, ativada_em, revogada}]}` |
| `POST /v1/admin/registrar` | admin | `{chaves: [{chave, nota}]}` | `{registradas}` |
| `POST /v1/admin/liberar` | admin | `{chave}` | `{ok}` · 404 |
| `POST /v1/admin/revogar` | admin | `{chave}` | `{ok}` · 404 |

As rotas de admin exigem `Authorization: Bearer <ADMIN_TOKEN>`, comparado em tempo constante.

## Testar localmente

```bash
cd servidor
npx wrangler d1 execute dpay-ativacao --local --file schema.sql
# .dev.vars com ADMIN_TOKEN e CHAVE_PRIVADA de desenvolvimento
npx wrangler dev --local --port 8787 --ip 0.0.0.0
# app debug no emulador: --dart-define=DPAY_ATIVACAO_URL=http://10.0.2.2:8787 --dart-define=DPAY_ATIVACAO_CHAVE=<pública de dev>
```

Só o build **debug** aceita `http://`, para o servidor local. O release fala apenas HTTPS.
