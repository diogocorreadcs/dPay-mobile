<p align="center">
  <img src="assets/banner.svg" alt="dPay mobile Banner" width="100%" />
</p>

<p align="center">
  <a href="https://github.com/diogocorreadcs/dPay-mobile"><img src="https://img.shields.io/badge/GitHub-181717?style=for-the-badge&logo=github&logoColor=white" alt="GitHub" /></a>
  <img src="https://img.shields.io/badge/Flutter-181717?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-181717?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/SQLite-181717?style=for-the-badge&logo=sqlite&logoColor=white" alt="SQLite" />
  <img src="https://img.shields.io/badge/Android-181717?style=for-the-badge&logo=android&logoColor=white" alt="Android" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-181717?style=for-the-badge&logo=opensourceinitiative&logoColor=white" alt="License MIT" /></a>
</p>

---

### Sobre o Projeto

O **dPay-mobile** é a versão Android do [**dPay**](https://github.com/diogocorreadcs/dPay), o aplicativo offline de gestão financeira e recibos para pequenos operadores de transporte escolar. Ele segue as telas, regras e mensagens do dPay desktop (Electron + React + SQLite, `v1.0.7`), adaptadas para toque e tela de celular, e mantém os dados no próprio aparelho.

---

### Funcionalidades

- Operação financeira e armazenamento **100% local e offline**. A internet só é usada na ativação (uma vez) e para consultar a última release no GitHub: ao abrir o app (aviso "Atualização disponível"), às **10h, 15h e 19h só no Wi-Fi** (notificação quando há versão nova) e em **Verificar atualizações agora**. Os botões de WhatsApp só abrem o app do WhatsApp.
- **Ativação (versão oficial):** na primeira abertura, o app pede o código de 16 caracteres enviado pelo administrador. A ativação é feita uma vez, no Wi-Fi, e vale para um único celular; depois disso, o app funciona offline. A versão de teste não pede código. Detalhes em [`docs/ATIVACAO.md`](docs/ATIVACAO.md).
- **Recibos:** código `RECIBO 00001`, busca por cliente, aluno, descrição, número ou CPF, filtros por cliente, aluno, situação (Todos / Em aberto / Parciais / Quitados), ano da parcela e nota fiscal, editor em tela cheia com assistente de parcela (aluno, mês e ano), extrato de pagamentos e resumo Total / Pago / Falta, além de **Repetir próximo mês** e do resumo do recibo enviado pelo **WhatsApp** do cliente.
- **Tela inicial:** Recebido no mês, Em aberto e parciais e Atrasados (parcela de mês anterior com saldo), filtros Todos / Em aberto / Parciais / Atrasados / Pagos, **recibos recorrentes** ("Gerar recibos do mês" com um toque), **Duplicar** e **catálogo de serviços** para preencher descrição e valor.
- **Relatório por período** em PDF ou CSV (recebido, recibos pagos, parciais e em aberto do intervalo), **bloqueio opcional por PIN ou digital/rosto**, backup compartilhável e conferência do arquivo antes de restaurar.
- **Receber e cobrar:** pagamento rápido (Quitar com um toque) ou parcial direto na lista e no recibo, com Pago e Falta recalculados na hora, e **cobrança no WhatsApp** com mensagem personalizável e variáveis (`%primeiro_nome%`, `%competencia%`, `%falta%`...), com guia de ajuda.
- **Assinaturas:** marcação de "Empresa assinou" e "Cliente assinou", com o cliente desenhando a assinatura na tela. Recibo assinado fica travado para edição.
- **PDF do recibo:** A4 com logo, dados da empresa e do cliente, extrato e assinaturas, para compartilhar ou salvar.
- **Clientes:** cadastro com CPF opcional validado, máscaras, resumo de recibos e saldo em aberto e **ficha do cliente** com histórico de recibos, **Novo recibo** e conversa no WhatsApp. A exclusão é bloqueada quando o cliente tem recibos.
- **Relatórios:** relatório por cliente e **por aluno** (com o responsável), com filtros combinados (ano da parcela, clientes, alunos, período, forma de pagamento, situação, nota fiscal e limite) e calendário de 12 meses, e **demonstrativo IRPF** anual com contratado, recebido e saldo separados por nota fiscal. Os dois saem em PDF, e o IRPF também em texto ("Copiar resumo").
- **Empresa:** perfil com nome, razão social, CNPJ, telefone, logo e assinatura (enviada ou desenhada). Sem logo cadastrada, os PDFs saem com o cabeçalho sem imagem.
- **Backup:** exportação e restauração em `.zip` (banco e imagens), com validação completa do arquivo, cópia de segurança antes de restaurar e volta automática em caso de falha. A data do último backup aparece em Ajustes, e a lista de recibos lembra em âmbar depois de 7 dias e alerta em vermelho depois de 30.
- **Ajustes:** tema **claro ou escuro**, mensagem de cobrança, backup, avisos de atualização, **manual ilustrado** (salvar e compartilhar o PDF) e **Contatar suporte** pelo WhatsApp.

---

### Instalação

Baixe o `dPay-mobile-<versão>.apk` da [última release](https://github.com/diogocorreadcs/dPay-mobile/releases/latest) no celular e abra o arquivo. O Android pede para permitir a instalação de apps do navegador na primeira vez. Para atualizar, use **Ajustes → Verificar atualizações agora** (ou toque no aviso de versão nova) e instale o novo APK por cima: os dados são mantidos.

---

### Desenvolvimento

Requisitos: Flutter 3.50.x e Android SDK 36.

```powershell
git clone https://github.com/diogocorreadcs/dPay-mobile.git
cd dPay-mobile
flutter pub get                 # dependências
flutter analyze                 # análise estática (deve ficar limpa)
flutter test                    # todos os testes
flutter run -d <id-do-aparelho> # roda no Android em modo debug
Copy-Item .env.example .env       # e preencha DPAY_SUPORTE e a ativação (o .env não vai para o Git; veja docs/ATIVACAO.md)
flutter build apk --debug --dart-define-from-file=.env   # build\app\outputs\flutter-apk\app-debug.apk
```

Ícones do app (só quando a arte mudar): `dart run flutter_launcher_icons`.

#### Build de release

O APK de release é assinado com a chave definida em `android/key.properties`, que **não** vai para o Git:

```properties
storePassword=<senha do keystore>
keyPassword=<senha da chave>
keyAlias=dpay
storeFile=<caminho absoluto do .jks, fora do repositório>
```

```powershell
flutter build apk --release --target-platform android-arm,android-arm64 --dart-define-from-file=.env
# build\app\outputs\flutter-apk\app-release.apk (publicado como dPay-mobile-<versão>.apk)
```

#### Versão de teste (7 dias)

O mesmo app, compilado com `DPAY_TESTE=true`, e publicado como `dPay-mobile-teste.apk`:

```powershell
flutter build apk --release --target-platform android-arm,android-arm64 --dart-define=DPAY_TESTE=true --dart-define-from-file=.env
Copy-Item build\app\outputs\flutter-apk\app-release.apk build\dPay-mobile-teste.apk
```

- O prazo conta da primeira abertura e fica na tabela `licenca` do banco (v5). Por isso vai junto no backup, e restaurar não reinicia o prazo. Atrasar o relógio também não devolve dias.
- Vencido o prazo, um aviso aparece no topo de todas as abas e as alterações são recusadas. Consultar, gerar PDFs, usar o WhatsApp e exportar o backup continuam liberados.
- A versão oficial tem o mesmo `applicationId` e a mesma chave e é instalada por cima da de teste. Na primeira abertura, ela pergunta se mantém os dados do teste ou se recomeça do zero (antes de apagar, guarda uma cópia em `dpay-antes-de-recomecar.zip`).
- **Limite:** sem servidor, desinstalar e reinstalar sem restaurar o backup recomeça o teste, só que sem nenhum dado.

#### Manual do usuário

O manual é gerado pelo próprio app (`lib/shared/manual_pdf.dart`) e aberto em **Empresa > Sobre o app > Manual do usuário**, pelo `PdfRenderer` do Android, com páginas e zoom. Para gerar o arquivo e distribuir:

```powershell
$env:DPAY_MANUAL_SAIDA = "$PWD\build\manual.pdf"; flutter test test/manual_test.dart
```

Sem o `key.properties`, o build de release usa a chave de debug (serve só para testes). Toda versão publicada precisa ser assinada com a **mesma** chave, ou o Android recusa a atualização.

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
| PDF | Gerado na hora com o pacote `pdf` (Helvetica padrão, A4, margem de 15 mm); nada fica guardado. |
| Visual | Paleta, raios e hierarquia do desktop em `lib/theme.dart`; fonte do sistema. |

---

### Estrutura e Armazenamento Local

| Caminho | Descrição |
| --- | --- |
| `lib/main.dart` | Abre o banco uma vez e monta a navegação (Recibos, Clientes, Relatórios e Empresa). |
| `lib/db/` | Banco e migrações, repositórios (clientes, recibos, empresa, relatórios) e backup. |
| `lib/models/` | Modelos de dados. |
| `lib/shared/` | Portes do desktop (dinheiro, validação, descrição da parcela), PDFs e verificação de atualização. |
| `lib/screens/` e `lib/widgets/` | Telas e peças de interface compartilhadas. |
| `test/` | Testes de regras, repositórios (SQLite em memória via `sqflite_common_ffi`), migrações, PDFs e telas. |
| `assets/` | `dpay-icon.png` e `dpay-icon-foreground.png` (arte do ícone do app, fora do APK) e `banner.svg` (cabeçalho deste README). |
| `docs/PLAN_DPAY.md` | Estado atual, decisões e próximas etapas. |
| `dpay.db` | Banco SQLite na área privada do app (`getDatabasesPath()`). O backup automático do Android está desligado. |
| `media/` | Logo e assinaturas, ao lado do banco. |

---

### Atualizações

Em **Ajustes → Verificar atualizações agora**, o app consulta a release `latest` do repositório [diogocorreadcs/dPay-mobile](https://github.com/diogocorreadcs/dPay-mobile/releases) e, se houver versão nova, mostra as notas e o botão **Baixar APK**, que abre o arquivo no navegador. Nada é baixado sem você tocar no botão, e sem conexão o aplicativo continua funcionando normalmente.

---

### Contribuição e Licença

Contribuições são bem-vindas. Para relatar problemas ou sugerir melhorias, abra uma [issue](https://github.com/diogocorreadcs/dPay-mobile/issues). Para propor alterações, envie um pull request com uma descrição clara do que foi modificado.

O dPay-mobile é distribuído sob a licença [MIT](LICENSE).
