import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'atualizacao.dart';
import 'recibo_pdf.dart';

const _verde = PdfColor.fromInt(0xFF156F4B);

/// Seção do manual: título e blocos (texto corrido ou lista com "- " no começo de cada item).
typedef _Secao = (String titulo, List<String> blocos);

// Só caracteres Latin-1 (sem travessão, reticências ou aspas curvas): a Helvetica do PDF não tem outros.
const List<_Secao> _secoes = [
  (
    'Para que serve o dPay',
    [
      'O dPay organiza os recibos de transporte escolar: clientes (os responsáveis), recibos de cada parcela, pagamentos recebidos, assinaturas, PDFs, relatórios e o demonstrativo para o Imposto de Renda. Tudo fica guardado no próprio celular e funciona sem internet.',
      'O app tem quatro abas, na barra de baixo:',
      '- Recibos: lista, busca e filtros dos recibos, e o botão Novo recibo.',
      '- Clientes: cadastro dos responsáveis e a ficha de cada um.',
      '- Relatórios: análise por cliente e por aluno, e o IRPF.',
      '- Empresa: seus dados, logo, assinatura, backup, atualizações e este manual.',
    ],
  ),
  (
    'Primeiros passos',
    [
      '- Na aba Empresa, preencha o Perfil da empresa (o Nome da empresa é obrigatório; CNPJ e telefone são opcionais) e toque em Salvar perfil.',
      '- Em Identidade visual, envie a Logo (PNG, JPG ou WebP de até 5 MB). Ela aparece no topo dos recibos e dos relatórios em PDF.',
      '- Em Assinatura da empresa, use Enviar imagem ou Desenhar assinatura.',
      '- Na aba Clientes, cadastre os responsáveis. Depois crie o primeiro recibo na aba Recibos.',
    ],
  ),
  (
    'Clientes',
    [
      'Toque em Novo cliente e informe o Nome. CPF, Telefone e Endereço são opcionais; o CPF é conferido e o telefone recebe a máscara (00) 00000-0000.',
      '- Buscar clientes procura por nome, CPF, telefone ou endereço.',
      '- Tocar em um cliente abre a ficha: dados de contato, quantidade de recibos, valor em aberto, total pago e o Histórico de recibos.',
      '- Na ficha, Novo recibo já abre o editor com o cliente escolhido; Editar altera o cadastro; o botão do WhatsApp abre a conversa com o telefone dele.',
      '- Excluir cliente só é possível quando ele não tem recibos. Com recibos, o histórico financeiro é preservado e a exclusão é recusada.',
    ],
  ),
  (
    'Criar e editar um recibo',
    [
      'Na aba Recibos, toque em Novo recibo.',
      '- Cliente: escolha o responsável (cadastre antes na aba Clientes).',
      '- Parcela de transporte escolar: escolha "do aluno" ou "da aluna", informe o Nome do(a) aluno(a), o Mês da parcela e o Ano.',
      '- Descrição do serviço: é preenchida com a sugestão da parcela, por exemplo "Transporte escolar do aluno Pedro, referente ao mês Março/2026". Ela continua editável; Usar sugestão da parcela volta ao texto sugerido.',
      '- Valor total (R\$): o valor da parcela.',
      '- Nota fiscal emitida para este recibo: marque quando houver nota. Os relatórios separam os valores com e sem NF.',
      '- Extrato de pagamentos: toque em Adicionar pagamento para cada valor recebido, com Data, Valor e Forma de pagamento (Pix, Dinheiro, Cheque, Cartão de Débito ou Cartão de Crédito). Remover apaga uma linha.',
      'O resumo mostra Total, Pago e Falta. O valor pago é sempre a soma do extrato, e um extrato que passe do valor total é recusado. Toque em Salvar recibo para gravar.',
      'Cada recibo recebe um número (RECIBO 00001, 00002...). Recibos não podem ser excluídos: corrija pelo Editar.',
    ],
  ),
  (
    'Lista de recibos',
    [
      '- Os indicadores do topo mostram quantos recibos existem, quantos têm saldo, o valor em aberto e quantos estão bloqueados por assinatura.',
      '- Buscar recibos procura por cliente, aluno ou descrição.',
      '- Todos, Em aberto e Quitados filtram pela situação. "Quitado" aparece em verde; "Saldo pendente" e "Falta" em âmbar.',
      '- Os filtros Cliente, Aluno, Ano da parcela e Nota fiscal (Todas, Com NF, Sem NF) se combinam.',
      '- Em cada recibo, Visualizar abre o documento e Editar abre o editor.',
      '- Quando o último backup tem mais de 30 dias, um aviso no topo leva direto para a seção de backup.',
    ],
  ),
  (
    'Visualizar, repetir e enviar',
    [
      'A visualização mostra o recibo como ele sai no PDF: empresa, cliente, descrição, parcela, extrato e assinaturas.',
      '- Editar recibo abre o editor (desativado em recibo assinado).',
      '- Repetir próximo mês abre o editor com um recibo novo para o mesmo cliente e aluno, já no mês seguinte e com a descrição atualizada. Confira e toque em Salvar recibo.',
      '- Compartilhar PDF abre o menu do Android (WhatsApp, e-mail, Drive...). Salvar PDF grava o arquivo na pasta que você escolher.',
      '- O botão do WhatsApp envia ao cliente um resumo do recibo: número, aluno, parcela, total, pago e quanto falta.',
    ],
  ),
  (
    'Assinaturas',
    [
      'Em Assinaturas deste recibo há duas marcações: Empresa assinou e Cliente assinou.',
      '- Empresa assinou usa a assinatura cadastrada na aba Empresa.',
      '- Ao marcar Cliente assinou, abre uma folha onde o cliente pode desenhar a assinatura na tela. Limpar apaga o desenho, Desfazer remove o último traço e Assinar em tela cheia gira o celular para a horizontal, com mais espaço; toque em Concluir para voltar. Salvar assinatura grava o desenho; Registrar sem desenho marca como assinado sem imagem.',
      '- Recibo assinado fica bloqueado para edição. Para alterar, desmarque as assinaturas antes; desmarcar a do cliente apaga o desenho.',
    ],
  ),
  (
    'Relatórios',
    [
      'A aba Relatórios tem três visões: Clientes, Alunos e IRPF.',
      '- Clientes e Alunos: escolha o Ano da parcela e, em Filtros, os clientes ou alunos, o período, a forma de pagamento, a situação, a nota fiscal e o limite. Aplicar atualiza; Limpar filtros volta ao padrão.',
      '- Cada cliente ou aluno mostra contratado, pago e em aberto, um calendário de 12 meses (verde quitado, âmbar com saldo) e os recibos com os pagamentos.',
      '- Contratado e saldo usam o ano da parcela; o recebido segue a data dos pagamentos.',
      '- IRPF: escolha o Ano-calendário para ver o resumo, os Recebimentos por mês e o Detalhamento por cliente / pagador. Copiar resumo leva o texto para colar em outro app.',
      '- Os botões de PDF geram o relatório por cliente e o demonstrativo do IRPF, para compartilhar ou salvar.',
    ],
  ),
  (
    'Backup e restauração',
    [
      'Os dados ficam só neste celular. Desinstalar o app ou perder o aparelho apaga tudo que não estiver em um backup.',
      '- Exportar backup gera um arquivo .zip com o banco e as imagens (logo e assinaturas). Guarde em um lugar fora do celular, como Drive ou e-mail.',
      '- Restaurar backup troca todos os dados atuais pelos do arquivo escolhido. Antes, o app confere o arquivo e guarda uma cópia do estado atual; se algo falhar, os dados anteriores voltam.',
      '- A seção mostra a data do último backup. Depois de 30 dias sem backup, a aba Recibos mostra um lembrete.',
    ],
  ),
  (
    'Atualizações',
    [
      'Em Sobre o app, Buscar atualizações consulta a última versão publicada. Havendo versão nova, Baixar APK abre o download no navegador; instale por cima da versão atual e os dados são mantidos. A internet só é usada nesse botão.',
    ],
  ),
  (
    'Versão de teste',
    [
      'A versão de teste funciona por 7 dias a partir da primeira abertura. Sobre o app mostra quantos dias faltam.',
      '- Terminado o prazo, um aviso aparece no topo de todas as abas e o app deixa de aceitar alterações: criar ou editar clientes e recibos, assinaturas, perfil da empresa e restauração de backup.',
      '- Continua possível consultar tudo, gerar e compartilhar PDFs, enviar resumos pelo WhatsApp e exportar o backup.',
      '- Para continuar, fale com o desenvolvedor e instale a versão oficial por cima da de teste. Na primeira abertura, ela pergunta se você quer manter os dados do teste ou recomeçar do zero.',
      '- O prazo do teste fica gravado junto com os dados e vai no backup: restaurar um backup não reinicia o prazo.',
    ],
  ),
  (
    'Dúvidas frequentes',
    [
      '- "Desmarque as assinaturas antes de alterar este recibo": o recibo está assinado; desmarque na visualização para editar.',
      '- "Este cliente tem recibos vinculados": clientes com recibos não podem ser excluídos.',
      '- O pagamento não salva: confira se a soma do extrato não passou do valor total.',
      '- Troquei de celular: exporte o backup no antigo, instale o dPay no novo e use Restaurar backup.',
    ],
  ),
];

/// Manual do usuário em A4, no visual dos recibos. Gerado na hora: sempre descreve a versão instalada.
Future<Uint8List> gerarManualPdf() {
  final documento = pw.Document(title: 'Manual do dPay-mobile', author: 'dPay');
  const corpo = pw.TextStyle(fontSize: 10.5, color: pdfTexto, lineSpacing: 2);
  documento.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(18 * PdfPageFormat.mm),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'dPay-mobile v$versaoApp · Manual do usuário',
            style: const pw.TextStyle(fontSize: 8, color: pdfSecundario),
          ),
          pw.Text(
            'Página ${context.pageNumber} de ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: pdfSecundario),
          ),
        ],
      ),
      build: (context) => [
        pw.Text(
          'MANUAL DO USUÁRIO',
          style: pw.TextStyle(fontSize: 9, color: _verde, fontWeight: pw.FontWeight.bold, letterSpacing: 1),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'dPay-mobile',
          style: pw.TextStyle(fontSize: 24, color: pdfTexto, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          'Recibos de transporte escolar no celular, sem internet. Versão $versaoApp.',
          style: const pw.TextStyle(fontSize: 11, color: pdfSecundario),
        ),
        pw.Divider(color: pdfBorda, height: 24),
        for (final (titulo, blocos) in _secoes) ...[
          pw.Header(
            level: 1,
            decoration: const pw.BoxDecoration(),
            padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
            child: pw.Text(
              titulo,
              style: pw.TextStyle(fontSize: 14, color: _verde, fontWeight: pw.FontWeight.bold),
            ),
          ),
          for (final bloco in blocos)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: bloco.startsWith('- ')
                  ? pw.Bullet(
                      text: latin1Seguro(bloco.substring(2)),
                      style: corpo,
                      bulletColor: _verde,
                      bulletSize: 3.5,
                      margin: const pw.EdgeInsets.only(left: 4),
                    )
                  : pw.Text(latin1Seguro(bloco), style: corpo),
            ),
        ],
      ],
    ),
  );
  return documento.save();
}
