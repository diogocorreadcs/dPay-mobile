# Plano do dPay-mobile

Referência: dPay desktop em `..\dPay` (tag `v1.0.7`). Os nomes de tabelas e colunas, os `CHECK`s, as mensagens e o fluxo das telas seguem o desktop.

## Estado atual (13/12/2026)

**v1.1.1** (`version: 1.1.1+5`, `versaoApp` em `lib/shared/atualizacao.dart`). `flutter analyze` limpo, **123 testes** passando e APKs compilando. Schema na **v6**. Builds sempre com `--dart-define-from-file=.env` (número do suporte, URL e chave pública da ativação; o `.env` fica fora do Git, modelo em `.env.example`). O app oficial só abre depois de ativado por código: veja **`docs/ATIVACAO.md`** (servidor em `servidor/`, Cloudflare Worker `dpay-ativacao` + D1).

| Bloco | Conteúdo | Situação |
| --- | --- | --- |
| Base | `sqflite`, schema v1 (`clientes`, `recibos`, `recibo_pagamentos`), `money.dart`, modelos, repositórios, primeiras telas | concluído |
| Bloco 1 · Etapa A | Tema com a paleta do desktop (`theme.dart`), cabeçalho, indicadores e status em verde e âmbar | concluído |
| Bloco 1 · Etapa B | `validation.dart` (CPF, CNPJ, telefone, WhatsApp); clientes com busca, resumo, edição, exclusão com trava e máscaras | concluído |
| Bloco 2 · Etapa C | Migração **v2** (NF e parcela), `transport_description.dart`, lista com busca, filtros e `RECIBO 00001`, editor em tela cheia com extrato, visualização somente leitura e Repetir próximo mês | concluído |
| Etapa D · Backup | `file_picker`; aba Empresa com exportar e restaurar o `.db` (`lib/db/backup.dart`): 6 verificações (tamanho e cabeçalho, leitura isolada, `integrity_check`, tabelas, `user_version` ≤ atual, `foreign_key_check`), cópia `dpay-antes-de-restaurar.db`, troca via `.tmp`, rollback e data do último backup em `backup-metadata.json` | concluído |
| Etapa E · Empresa | Migração **v3** (`empresa`, linha única `id = 1`), `EmpresaRepo` (nome obrigatório, CNPJ validado, CNPJ e telefone só com dígitos, imagens PNG/JPG/WebP até 5 MB em `media/` ao lado do banco, limpeza das imagens sem uso), aba Empresa com perfil, logo, assinatura enviada ou desenhada, e cabeçalho da empresa na visualização do recibo. Backup em `.zip` (`archive`) com `database/dpay.db` e `media/`, reconhecido pelos primeiros bytes (o `.db` da Etapa D continua aceito), checagens do zip (itens demais, caminho inválido, 50 MB descompactado), troca de banco e `media/` com volta automática e cópia em `dpay-antes-de-restaurar.zip` | concluído |
| Etapa F · Assinaturas | Migração **v4** (`status_assinatura`, `assinado_em`, `assinatura_cliente_path`, `empresa_assinou`, `empresa_assinada_em`); `RecibosRepo.registrarAssinatura` e trava no `salvar` ("Desmarque as assinaturas antes de alterar este recibo."); seção "Assinaturas deste recibo" na visualização, com folha para o cliente desenhar (`Limpar`, `Registrar sem desenho`, `Salvar assinatura`; PNG em `media/assinatura-cliente-<id>-*.png`, apagado ao desmarcar); blocos de assinatura no documento; lista com situação das assinaturas, Editar desativado e indicador "Bloqueados por assinatura" (grade 2×2, **sem filtro**, como no desktop); editor recusa recibo assinado; `AreaAssinatura` compartilhada em `lib/widgets/assinatura.dart` | concluído |
| Etapa G · PDF | `pdf` + `share_plus`. `gerarReciboPdf` (`lib/shared/recibo_pdf.dart`): A4, margem de 15 mm, layout do `renderHtml` do desktop, Helvetica padrão com `latin1Seguro` (fora do Latin-1 vira "?"), imagem ilegível fica de fora. Gerado na hora, sem `pdf_path` e sem migração v5: "Compartilhar PDF" (menu do Android) e "Salvar PDF" (`file_picker`), nome `recibo_<cliente>_<AAAAMMDDHHmmss>.pdf` | concluído |
| Etapa H1 · Relatórios | `RelatoriosRepo` (`lib/db/relatorios_repo.dart`), portes do `customerReportRepository` e do `annualTaxRepository` sem o valor pago sem extrato: uma consulta com `LEFT JOIN` nos pagamentos e agrupamento em Dart; `criado_em` convertido de UTC para hora local; recibo sem parcela usa o mês e o ano da emissão. Aba **Relatórios** (4ª) com "Por cliente" (ano da parcela, folha "Filtros (n)" com clientes, período, forma, situação, nota fiscal e limite; totais com e sem NF; calendário de 12 meses; recibos com pagamentos filtrados) e "IRPF" (ano-calendário, resumo, recebimentos por mês, detalhamento por cliente, "Copiar resumo" via `Clipboard`) | concluído |
| Etapa H2 · PDF dos relatórios | `lib/shared/relatorios_pdf.dart`: `gerarRelatorioClientesPdf` (A4 retrato: totais com e sem NF, legenda, calendário de 12 meses com cor e situação escrita, recibos e pagamentos filtrados) e `gerarDemonstrativoIrpfPdf` (A4 paisagem: resumo, tabela mensal com total e detalhamento de 8 colunas), margem de 15 mm, `latin1Seguro` e as peças do PDF do recibo; nomes `relatorio_clientes_<carimbo>.pdf` e `demonstrativo_irpf_<ano>_<carimbo>.pdf`. `BotoesPdf` e `compartilharOuSalvarPdf` (`lib/widgets/pdf_acoes.dart`) usados nas duas visões de Relatórios e na visualização do recibo | concluído |
| v1.0.0 · Lançamento | Licença MIT, `assets/banner.svg` e README; ícone do app com a marca (`flutter_launcher_icons` só em dev, ícone adaptativo e monocromático); logo da empresa nos PDFs dos relatórios; "Buscar atualizações" na aba Empresa (release `latest` do GitHub pelo `HttpClient`, links aceitos só do próprio repositório, APK aberto no navegador com `url_launcher`; permissão INTERNET só para isso); assinatura de release por `android/key.properties` (fora do Git) | concluído |
| v1.0.1 · Melhorias | PDFs só com a logo da empresa (caixa única 150x60); relatório **por aluno** e filtros de clientes e alunos combinados (a seleção ganha do limite); ficha do cliente com histórico, Novo recibo e WhatsApp; resumo do recibo pelo WhatsApp; lista de recibos com filtro de cliente, aluno e Em aberto; lembrete de backup após 30 dias; assinatura em tela cheia na horizontal com Desfazer | concluído |
| v1.0.2 · Teste e manual | Migração **v5** (`licenca`, linha única: início e último acesso do teste, escolha de migração). Build de teste por `--dart-define=DPAY_TESTE=true` (`dPay-mobile-teste.apk`): 7 dias, `exigirLicencaAtiva()` nas escritas dos repositórios e na restauração, aviso no topo das abas; licença mesclada ao restaurar (início mais antigo, último acesso mais recente); versão oficial por cima pergunta manter ou recomeçar do zero (`lib/db/licenca.dart`). Manual do usuário em PDF gerado pelo app (`lib/shared/manual_pdf.dart`) e visualizador com `PdfRenderer` nativo via `MethodChannel('dpay/pdf')` em `MainActivity.kt`, `PageView` e `InteractiveViewer` (`lib/screens/manual_screen.dart`). "Buscar atualizações" ignora o `-teste.apk` da release | concluído |
| v1.1.0 · Ajustes, cobrança e desempenho | 5ª aba **Ajustes** (tela Configurações, `lib/screens/configuracoes_screen.dart`) com tema, mensagem de cobrança, backup e restauração (saíram da aba Empresa), avisos de atualização, Contatar suporte e Sobre o app. **Tema escuro**: as cores de `theme.dart` viram getters que leem `temaEscuro`; `trocarTema` marca toda a árvore para reconstruir; logos e assinaturas sobre `corPapel` (`emPapel`) e traço sempre `corTinta`. Preferências em `preferencias.json` ao lado do banco (restaurar backup não as troca). **Atualização automática** nativa (`AtualizacaoAgendada.kt`): `AlarmManager.setWindow` às 10h, 15h e 19h (janela de 15 min), só com Wi-Fi, notificação no canal "Atualizações", reagendada ao religar e ao atualizar; permissão `POST_NOTIFICATIONS` pedida uma vez e por botão (`MethodChannel('dpay/avisos')`). Aviso "Atualização disponível" ao abrir e ao voltar ao app (no máximo 1 consulta por hora). **Pagamento rápido/parcial** (`RecibosRepo.registrarPagamento`, folha em `lib/widgets/pagamento_rapido.dart`) na lista e na visualização. **Cobrança no WhatsApp** com modelo e variáveis (`lib/shared/cobranca.dart`) e guia das variáveis. Filtros Todos / Em aberto / Parciais / Quitados e busca também por número e CPF (texto normalizado uma vez por carga). Lembrete de backup em dois níveis (7 e 30 dias). **Suporte** (`lib/shared/suporte.dart`): `whatsapp://` e, sem WhatsApp, navegador ou copiar número. Manual reescrito com telas desenhadas em vetor, marcadores e setas, mais Salvar e Compartilhar. Migração **v6**: só índices (`idx_recibos_criado`, `idx_pagamentos_recibo_valor` cobrindo a soma, `idx_clientes_nome`) | concluído |
| v1.1.1 · Ativação por código | App oficial bloqueado até ativar (`lib/screens/ativacao_screen.dart`: só "Insira o código do aplicativo:" e a ajuda); o de teste (`modoTeste`) não pede código. Código de 16 caracteres Base32 de Crockford, número de 80 bits múltiplo de 65521 e 65519 (`lib/shared/ativacao.dart` = `servidor/src/chave.js`). Ativação só no Wi-Fi, `POST /v1/ativar` no Worker, que prende o código a um único aparelho (SHA-256 do ANDROID_ID + pacote, `Ativacao.kt`) e devolve uma assinatura ECDSA P-256; o app guarda `ativacao.json` ao lado do banco (fora do backup) e confere a assinatura offline a cada abertura. Admin: `servidor/admin.mjs` (gerar, listar, liberar, revogar) | concluído |

Correção registrada: um `setState(() => _x = future)` devolvia a `Future` e quebrava o filtro e as recargas no modo debug. A regra agora é usar callback com chaves (veja `CLAUDE.md`).

## Decisões vigentes

- Sem `intl` e sem gerenciadores de estado (Provider, Riverpod ou Bloc): só `setState` e `FutureBuilder`.
- Dinheiro sempre em **centavos inteiros**.
- Valor pago = `SUM(recibo_pagamentos.valor)`, a única fonte. Não existe "valor pago sem discriminação" (o desktop tem; o mobile decidiu não ter).
- Um extrato cuja soma passe do valor total é **recusado**.
- Pagamentos são lançados no editor do recibo, como no desktop (salvar substitui o extrato inteiro numa transação), ou pelo **Receber** (v1.1.0), que acrescenta um pagamento com as mesmas regras: recibo assinado recusa e o pago nunca passa do total.
- Excluir recibo não existe (igual ao desktop). Cliente com recibos não pode ser excluído.
- CPF e telefone são gravados só com dígitos e formatados na exibição.
- A busca e os filtros da lista de recibos são feitos na tela, sobre `listar()`, como no desktop.
- Fonte do sistema, sem fonte embutida no APK.
- **Relatório por aluno sem migração:** o aluno já está em `recibos.parcela_nome_aluno` (v2). Um aluno é o responsável + o nome sem acento e sem maiúsculas; recibo sem aluno vira "Aluno não informado" daquele responsável. Filtros de clientes e de alunos se combinam nas visões Clientes e Alunos.
- **A seleção ganha do limite:** com clientes ou alunos selecionados, o "Limite X" não é aplicado (no desktop o Top N vale dentro da seleção).
- **Logo dos PDFs numa caixa só:** 150x60 pt, sem distorcer, no recibo e nos relatórios (`logoPdf`).
- **Assinatura em tela cheia sem pacote:** `SystemChrome.setPreferredOrientations` deixa na horizontal e volta ao padrão ao fechar; o PNG continua 720x160.
- **PDFs só com a logo da empresa:** sem logo cadastrada (ou com o arquivo sumido ou inválido), o cabeçalho sai sem imagem. Diferente do desktop, a marca do dPay nunca entra como substituta.
- **Pacotes novos só na etapa que exige**, avaliados caso a caso antes de instalar.
- **Teste sem servidor:** o prazo fica no banco e no backup; não há trava que sobreviva a desinstalar sem backup (decisão de 13/12/2026). Teste e oficial com o mesmo `applicationId` e a mesma chave.
- **Visualizador de PDF sem pacote:** `PdfRenderer` do Android por `MethodChannel`.
- **Agendamento e notificação sem pacote (v1.1.0):** `AlarmManager` e `Notification.Builder` nativos em Kotlin, em vez de `workmanager` + `flutter_local_notifications` + `connectivity_plus`. Sem `SCHEDULE_EXACT_ALARM`: o horário tem janela de 15 minutos e o Doze pode adiar.
- **Número do suporte fora do Git:** vem do `.env` por `String.fromEnvironment('DPAY_SUPORTE')`. Ele continua dentro do APK compilado; o `.env` só evita que fique no repositório.
- Migrações: acrescentar a próxima versão na lista `_migracoes` de `database.dart`; nunca editar uma versão já instalada. Cada migração ganha um teste que parte da versão anterior.

## Próximas etapas (em ordem)

1. **Ações extras, caso a caso:** WhatsApp do cliente (`toWhatsAppPhoneNumber` já existe; avaliar `url_launcher`) e um atalho para o relatório do cliente.

## Ressalvas conhecidas

- **PDF sem histórico:** o PDF não é guardado (o desktop guarda em `pdfs/` e grava `pdf_path`). Para ter histórico de emitidos, criar a v5 com `pdf_path` e incluir `pdfs/` no backup.

- **Assinatura da empresa no recibo:** como no desktop, o recibo mostra a assinatura **atual** do perfil quando "Empresa assinou" está marcado. Trocar a assinatura no perfil muda os recibos antigos.
- **Assinatura do cliente desenhada:** é uma extensão do mobile (o desktop só marca "Cliente assinou"). O desktop exibe a imagem se `assinatura_cliente_path` estiver preenchido, mas não restaura backup do mobile.

- **Backup do mobile ≠ backup do desktop:** o layout do `.zip` é o mesmo, mas os esquemas diferem e um não restaura o outro. A exportação copia o arquivo depois de `wal_checkpoint(TRUNCATE)` porque `VACUUM INTO` exige SQLite 3.27 e o `minSdk` é 24.

- **Calendário em inglês:** `escolherData` em `lib/widgets/pagina.dart` mostra os nomes dos meses em inglês, porque o `flutter_localizations` ainda depende do Material antigo e não do `material_ui`. Os botões estão em pt-BR e só o modo calendário está ativo.
- **Cursor nas máscaras:** `Mascara` em `lib/widgets/pagina.dart` leva o cursor para o fim ao editar no meio do número.
- **Recibos sem parcela:** recibos criados antes da v2 têm a parcela nula. No editor, entram com "do aluno", o mês atual e o nome em branco, e a descrição não é sobrescrita.
- **Clientes antigos com CPF formatado:** clientes cadastrados antes do Bloco 1 podem ter CPF com pontos. Abrir e salvar o cliente uma vez normaliza.
- **Relatórios sem valor sem extrato:** o desktop atribui o pago sem extrato ao mês da parcela; no mobile o pago é só a soma dos pagamentos, então os totais coincidem com o desktop apenas quando todo pagamento tem extrato.
- **Versão em dois lugares:** ao publicar uma versão, mudar o `version:` do `pubspec.yaml` e o `versaoApp`; o teste `atualizacao_test.dart` falha se ficarem diferentes.
- **Mesma chave sempre:** toda release precisa sair assinada com o mesmo keystore; perder o keystore impede atualizar o app instalado.
- **Sem busca no seletor de cliente:** o seletor de cliente do editor é uma lista simples, que fica longa com muitos clientes.
