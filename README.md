<p align="center">
  <img src="https://img.shields.io/badge/Flutter-181717?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-181717?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/SQLite-181717?style=for-the-badge&logo=sqlite&logoColor=white" alt="SQLite" />
  <img src="https://img.shields.io/badge/Android-181717?style=for-the-badge&logo=android&logoColor=white" alt="Android" />
</p>

---

### Sobre o Projeto

O **dPay-mobile** é a versão Android do **dPay**, o app offline de recibos para pequenos operadores de transporte escolar. Ele segue as telas, regras e mensagens do dPay desktop (Electron + React + SQLite, `v1.0.7`), adaptadas para toque e tela de celular.

A filosofia é a mesma do desktop: controle manual, clareza e rapidez. Nenhuma automação escondida, nenhum serviço externo e o mínimo de abstração.

---

### Funcionalidades

- Operação **100% local e offline**: o banco SQLite fica na área privada do app (`getDatabasesPath()/dpay.db`) e o backup automático do Android está desligado (`android:allowBackup="false"`).
- Cadastro, edição, busca e exclusão de clientes, com CPF opcional validado, máscaras de CPF e telefone e resumo de recibos e saldo em aberto. A exclusão é bloqueada quando o cliente tem recibos.
- Recibos com código `RECIBO 00001`, busca por cliente ou descrição e filtros por situação, ano da parcela e nota fiscal.
- Editor em tela cheia com assistente de parcela (do/da, aluno, mês e ano), descrição editável, nota fiscal, extrato de pagamentos (adicionar e remover) e resumo Total / Pago / Falta.
- **Repetir próximo mês** a partir de um recibo existente.
- Visualização somente leitura do recibo, que será a base do PDF.

O que ainda falta (backup, empresa, assinaturas, PDF, relatórios e IRPF) está em [`docs/PLAN_DPAY.md`](docs/PLAN_DPAY.md).

---

### Arquitetura

| Decisão | Como |
| --- | --- |
| Banco | `sqflite` com SQL escrito à mão, `PRAGMA foreign_keys = ON` e migrações numeradas (`user_version`) em `lib/db/database.dart`. |
| Dinheiro | Sempre **centavos inteiros** (`int`); conversão e formatação pt-BR em `lib/shared/money.dart`, sem `intl`. |
| Valor pago | Nunca é gravado: vem sempre de `SUM(recibo_pagamentos.valor)`, a única fonte da verdade. |
| Datas | Pagamentos em `YYYY-MM-DD`; carimbos de criação e alteração em ISO-8601 UTC. |
| Estado da UI | Só `setState` e `FutureBuilder`, sem Provider, Riverpod ou Bloc. |
| Regras | Validação e travas nos repositórios (com transação quando há mais de uma escrita) e `CHECK`s no schema; mensagens em pt-BR iguais às do desktop. |
| Visual | Paleta, raios e hierarquia do desktop em `lib/theme.dart`; fonte do sistema. |

---

### Estrutura do Projeto

| Caminho | Descrição |
| --- | --- |
| `lib/main.dart` | Abre o banco uma vez e monta a navegação (Recibos e Clientes). |
| `lib/theme.dart` | Cores do dPay e `ThemeData` (Material 3). |
| `lib/db/` | `database.dart` (abertura, schema, migrações e helpers de data), `clientes_repo.dart` e `recibos_repo.dart`. |
| `lib/models/` | `Cliente`, `Recibo` e `Pagamento`. |
| `lib/shared/` | Portes do desktop: `money.dart`, `validation.dart` e `transport_description.dart`. |
| `lib/screens/` | Clientes, lista de recibos, editor e visualização do recibo. |
| `lib/widgets/pagina.dart` | Cabeçalho, indicadores, resumo financeiro, máscara de digitação e seletor de data. |
| `test/` | Testes de regras, repositórios (SQLite em memória via `sqflite_common_ffi`), migração e telas. |
| `docs/PLAN_DPAY.md` | Estado atual, decisões e próximas etapas. |

---

### Comandos

Requisitos: Flutter 3.50.x e Android SDK 36. No Windows deste projeto o Flutter fica em `C:\src\flutter\bin`.

```powershell
flutter pub get                 # dependências
flutter analyze                 # análise estática (deve ficar limpa)
flutter test                    # todos os testes
flutter devices                 # lista o aparelho conectado via USB
flutter run -d <id-do-aparelho> # roda no Android em modo debug
flutter build apk --debug       # gera build\app\outputs\flutter-apk\app-debug.apk
```

Antes de concluir qualquer mudança: `flutter analyze` sem avisos e `flutter test` passando.
