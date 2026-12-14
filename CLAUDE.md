# CLAUDE.md — dPay-mobile

App Android (Flutter 3.50.x, Dart) que replica o dPay desktop (`..\dPay`, Electron + React + SQLite, `v1.0.7`). UI, mensagens, commits e nomes de tabelas e colunas em **pt-BR**.

**Leia primeiro:** `docs/PLAN_DPAY.md` (estado atual, decisões e próximas etapas). Para qualquer tela ou regra nova, confira antes o equivalente no desktop (`..\dPay\src\renderer\pages`, `src\main\repositories`, `src\shared`, `.github\skills`).

## Regras inegociáveis

- Dinheiro em **centavos inteiros** (`int`). Use `moneyToCents`, `centsToMoneyInput` e `formatCurrency` de `lib/shared/money.dart`.
- Valor pago **nunca é gravado**: sempre `SUM(recibo_pagamentos.valor)`. Um extrato acima do total é recusado.
- Sem `intl` e sem Provider, Riverpod ou Bloc: só `setState` e `FutureBuilder`.
- `setState` **sempre com chaves** quando atribui uma `Future`: `setState(() { _lista = repo.listar(); });`. A forma com seta devolve a `Future` e quebra no modo debug.
- `PRAGMA foreign_keys = ON`; SQL sempre com parâmetros (`?`); várias escritas dentro de `db.transaction`.
- Migração nova = **acrescentar** um item em `_migracoes` (`lib/db/database.dart`), com teste partindo da versão anterior. Nunca editar uma versão já publicada.
- Erro de regra = `throw DpayErro('mensagem do desktop')`; a tela mostra com `mensagemErro(e)`.
- Pacote novo só na etapa que exige, e só depois de combinar com o usuário.
- Material vem de `package:material_ui/material_ui.dart` (o `package:flutter/material.dart` está obsoleto nesta versão).

## Convenções de UI (iguais ao desktop)

- As cores ficam em `lib/theme.dart` (`corPrimaria #156F4B`, `corPago`, `corPendente` / `corPendenteFundo`, `corErro`). Não use cores soltas nas telas.
- Use as peças de `lib/widgets/pagina.dart`: `Cabecalho` (seção em caixa alta, título e apoio), `Indicadores`, `RotuloSecao`, `ResumoFinanceiro` (Total / Pago / Falta), `Superficie` (superfície plana com borda), `Mascara` e `escolherData`; para desenhar assinatura, `AreaAssinatura` e `AssinaturaDesenhada` de `lib/widgets/assinatura.dart`; para PDF, `BotoesPdf` de `lib/widgets/pdf_acoes.dart`.
- Superfícies planas com borda de 1px `#DCE5DF`, raio de 6 e sem card dentro de card; rótulo sempre acima do campo; botões de 48dp (`botaoCompacto` = 40dp dentro de listas).
- Status em texto colorido ("Quitado" em verde, "Saldo pendente" e "Falta" em âmbar). Números com `numerosTabulares`.

## Estrutura

`lib/db/` (banco e repositórios) · `lib/models/` · `lib/shared/` (portes do desktop) · `lib/screens/` · `lib/widgets/` · `test/` (`helpers.dart` tem `bancoDeTeste`, `salvarRecibo`, `pagamento`, `esperarBanco` e `telaAlta`).

## Ferramentas do ambiente

- **codegraph**: o índice fica em `.codegraph/` (CLI `codegraph`, no `.gitignore`). Antes de alterar um símbolo, veja quem o chama com `codegraph callers <símbolo>` ou `codegraph node <símbolo>`. Para buscar ou explorar, use `codegraph query <termo>`, `codegraph explore <área>` e `codegraph context <tarefa>`. Depois de editar muito, rode `codegraph sync`; `codegraph status` mostra o estado do índice.

## Verificação (antes de concluir qualquer mudança)

O Flutter fica em `C:\src\flutter\bin` e não está no PATH do Bash: use `export PATH="/c/src/flutter/bin:$PATH"`.

```bash
dart format -l 120 lib test
flutter analyze        # precisa ficar "No issues found!"
flutter test           # todos passando
flutter build apk --debug --dart-define-from-file=.env   # .env fora do Git (copie de .env.example)
flutter run -d RXGL30DPLFP   # SM S731B via USB (só quando o usuário pedir)
```

Testes de tela com SQLite: abrir o banco dentro de `tester.runAsync`, esperar com `esperarBanco(tester)`, fechar com `addTearDown` (o banco em memória é compartilhado entre testes se ficar aberto) e não usar `pumpAndSettle` com indicador de carregamento na tela.
