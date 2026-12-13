# Plano do dPay-mobile

Referência: dPay desktop em `..\dPay` (tag `v1.0.7`). Os nomes de tabelas e colunas, os `CHECK`s, as mensagens e o fluxo das telas seguem o desktop.

## Estado atual (13/12/2026)

`flutter analyze` limpo, **41 testes** passando e APK de debug compilando. Schema na **v2**.

| Bloco | Conteúdo | Situação |
| --- | --- | --- |
| Base | `sqflite`, schema v1 (`clientes`, `recibos`, `recibo_pagamentos`), `money.dart`, modelos, repositórios, primeiras telas | concluído |
| Bloco 1 · Etapa A | Tema com a paleta do desktop (`theme.dart`), cabeçalho, indicadores e status em verde e âmbar | concluído |
| Bloco 1 · Etapa B | `validation.dart` (CPF, CNPJ, telefone, WhatsApp); clientes com busca, resumo, edição, exclusão com trava e máscaras | concluído |
| Bloco 2 · Etapa C | Migração **v2** (NF e parcela), `transport_description.dart`, lista com busca, filtros e `RECIBO 00001`, editor em tela cheia com extrato, visualização somente leitura e Repetir próximo mês | concluído |
| Etapa D · Backup | `file_picker`; aba Empresa com exportar e restaurar o `.db` (`lib/db/backup.dart`): 6 verificações (tamanho e cabeçalho, leitura isolada, `integrity_check`, tabelas, `user_version` ≤ atual, `foreign_key_check`), cópia `dpay-antes-de-restaurar.db`, troca via `.tmp`, rollback e data do último backup em `backup-metadata.json` | concluído |

Correção registrada: um `setState(() => _x = future)` devolvia a `Future` e quebrava o filtro e as recargas no modo debug. A regra agora é usar callback com chaves (veja `CLAUDE.md`).

## Decisões vigentes

- Sem `intl` e sem gerenciadores de estado (Provider, Riverpod ou Bloc): só `setState` e `FutureBuilder`.
- Dinheiro sempre em **centavos inteiros**.
- Valor pago = `SUM(recibo_pagamentos.valor)`, a única fonte. Não existe "valor pago sem discriminação" (o desktop tem; o mobile decidiu não ter).
- Um extrato cuja soma passe do valor total é **recusado**.
- Pagamentos são lançados **dentro do editor do recibo**, como no desktop. Salvar substitui o extrato inteiro numa transação.
- Excluir recibo não existe (igual ao desktop). Cliente com recibos não pode ser excluído.
- CPF e telefone são gravados só com dígitos e formatados na exibição.
- A busca e os filtros da lista de recibos são feitos na tela, sobre `listar()`, como no desktop.
- Fonte do sistema, sem fonte embutida no APK.
- **Pacotes novos só na etapa que exige**, avaliados caso a caso antes de instalar.
- Migrações: acrescentar a próxima versão na lista `_migracoes` de `database.dart`; nunca editar uma versão já instalada. Cada migração ganha um teste que parte da versão anterior.

## Próximas etapas (em ordem)

1. **Empresa (Etapa E, migração v3):** tabela `empresa` com linha única (`id = 1`). Tela com `Nome da empresa *`, `Razão social`, `CNPJ` (máscara e validação), `Telefone`, `Logo` e assinatura (imagem ou desenho com `Limpar`) e `Salvar perfil`. O cabeçalho da empresa entra na visualização do recibo. Pacotes a avaliar: `image_picker` (o `path_provider` não é necessário: `getDatabasesPath()` basta). O backup passa a ser `.zip` (`archive`) com `database/dpay.db` e `media/`, como no desktop, aceitando ainda o `.db` da Etapa D.
2. **Assinaturas (Etapa F, migração v4):** `status_assinatura`, `assinado_em`, `assinatura_cliente_path`, `empresa_assinou` e `empresa_assinada_em`. Recibo assinado não pode ser editado ("Desmarque as assinaturas antes de alterar este recibo."); filtro "Bloqueados por assinatura" e o indicador correspondente.
3. **PDF (Etapa G):** gerar o PDF a partir da visualização e compartilhar. Pacotes a avaliar: `pdf` + `printing` ou `share_plus`.
4. **Relatórios e IRPF (Etapa H):** relatório por cliente e período (filtros, calendário, Com NF / Sem NF) e Demonstrativo IRPF (Recebimentos por mês, Detalhamento por cliente / pagador). Portes de `customerReportRepository` e `annualTaxRepository`. Aba Relatórios com IRPF como segunda opção.
5. **Ações extras, caso a caso:** WhatsApp do cliente (`toWhatsAppPhoneNumber` já existe; avaliar `url_launcher`) e um atalho para o relatório do cliente.

## Ressalvas conhecidas

- **Backup só com o `.db`:** não é compatível com o backup `.zip` do desktop (esquemas diferentes). A exportação copia o arquivo depois de `wal_checkpoint(TRUNCATE)` porque `VACUUM INTO` exige SQLite 3.27 e o `minSdk` é 24.

- **Calendário em inglês:** `escolherData` em `lib/widgets/pagina.dart` mostra os nomes dos meses em inglês, porque o `flutter_localizations` ainda depende do Material antigo e não do `material_ui`. Os botões estão em pt-BR e só o modo calendário está ativo.
- **Cursor nas máscaras:** `Mascara` em `lib/widgets/pagina.dart` leva o cursor para o fim ao editar no meio do número.
- **Recibos sem parcela:** recibos criados antes da v2 têm a parcela nula. No editor, entram com "do aluno", o mês atual e o nome em branco, e a descrição não é sobrescrita.
- **Clientes antigos com CPF formatado:** clientes cadastrados antes do Bloco 1 podem ter CPF com pontos. Abrir e salvar o cliente uma vez normaliza.
- **Sem busca no seletor de cliente:** o seletor de cliente do editor é uma lista simples, que fica longa com muitos clientes.
