import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'atualizacao.dart';
import 'cobranca.dart';
import 'recibo_pdf.dart';

// Paleta do app (lib/theme.dart, tema claro): as telas do manual são desenhadas com ela, sem prints.
const _verde = PdfColor.fromInt(0xFF156F4B);
const _canvas = PdfColor.fromInt(0xFFF6F9F7);
const _verdeSuave = PdfColor.fromInt(0xFFE3F2EB);
const _verdeEscuro = PdfColor.fromInt(0xFF0F4C33);
const _erro = PdfColor.fromInt(0xFFB91C1C);
const _erroFundo = PdfColor.fromInt(0xFFFEE2E2);
const _branco = PdfColors.white;
// Marcadores dos passos: laranja forte, que não existe no app, para não se confundir com a tela.
const _marca = PdfColor.fromInt(0xFFE4572E);

// ---------------------------------------------------------------------------------------------------
// Peças da tela do celular. Cada uma pode levar o número do passo: a peça ganha borda laranja e, à
// direita, uma seta com o número apontando para ela.

pw.Widget _marcado(pw.Widget peca, int? passo) {
  if (passo == null) return peca;
  return pw.Row(
    children: [
      pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(1),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _marca, width: 1.4),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: peca,
        ),
      ),
      pw.CustomPaint(
        size: const PdfPoint(11, 8),
        painter: (canvas, tamanho) {
          final meio = tamanho.y / 2;
          canvas
            ..setStrokeColor(_marca)
            ..setLineWidth(1.3)
            ..moveTo(tamanho.x, meio)
            ..lineTo(4, meio)
            ..strokePath()
            ..setFillColor(_marca)
            ..moveTo(0, meio)
            ..lineTo(5, tamanho.y)
            ..lineTo(5, 0)
            ..closePath()
            ..fillPath();
        },
      ),
      _numero(passo),
    ],
  );
}

pw.Widget _numero(int passo, {double tamanho = 12}) => pw.Container(
  width: tamanho,
  height: tamanho,
  alignment: pw.Alignment.center,
  decoration: const pw.BoxDecoration(color: _marca, shape: pw.BoxShape.circle),
  child: pw.Text(
    '$passo',
    style: pw.TextStyle(fontSize: tamanho * .6, color: _branco, fontWeight: pw.FontWeight.bold),
  ),
);

pw.TextStyle _t(double tamanho, {PdfColor cor = pdfTexto, bool negrito = false}) =>
    pw.TextStyle(fontSize: tamanho, color: cor, fontWeight: negrito ? pw.FontWeight.bold : null);

pw.Widget _texto(String texto, {double tamanho = 5.5, PdfColor cor = pdfSecundario, bool negrito = false}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Text(
        latin1Seguro(texto),
        style: _t(tamanho, cor: cor, negrito: negrito),
      ),
    );

/// Cabeçalho das telas: seção em caixa alta, título e apoio.
pw.Widget _cab(String secao, String titulo, [String? apoio]) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 5),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(latin1Seguro(secao), style: _t(4.5, cor: pdfSecundario, negrito: true)),
      pw.Text(latin1Seguro(titulo), style: _t(9.5, negrito: true)),
      if (apoio != null) pw.Text(latin1Seguro(apoio), style: _t(5, cor: pdfSecundario)),
    ],
  ),
);

/// Campo com o rótulo acima, como os do app.
pw.Widget _campo(String rotulo, String valor, {int? passo}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 4),
  child: _marcado(
    pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(4, 2, 4, 3),
      decoration: pw.BoxDecoration(
        color: _branco,
        border: pw.Border.all(color: pdfBorda, width: .6),
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(latin1Seguro(rotulo), style: _t(4.3, cor: pdfSecundario, negrito: true)),
          pw.Text(latin1Seguro(valor), style: _t(5.8)),
        ],
      ),
    ),
    passo,
  ),
);

/// Botão de 48dp: cheio (verde) ou contornado.
pw.Widget _botao(String texto, {bool cheio = true, int? passo, PdfColor? cor}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 4),
  child: _marcado(
    pw.Container(
      height: 15,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: cheio ? (cor ?? _verde) : _branco,
        border: cheio ? null : pw.Border.all(color: pdfBorda, width: .6),
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Text(latin1Seguro(texto), style: _t(5.5, cor: cheio ? _branco : pdfTexto, negrito: true)),
    ),
    passo,
  ),
);

/// Dois botões lado a lado (ex.: Compartilhar PDF e Salvar PDF).
pw.Widget _botoes(String a, String b, {int? passo}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 4),
  child: _marcado(
    pw.Row(
      children: [
        pw.Expanded(child: _botao(a)),
        pw.SizedBox(width: 3),
        pw.Expanded(child: _botao(b, cheio: false)),
      ],
    ),
    passo,
  ),
);

/// Botões segmentados (filtros, visões, tema): o escolhido em verde-claro.
pw.Widget _segmentos(List<String> opcoes, String escolhido, {int? passo}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 4),
  child: _marcado(
    pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: pdfBorda, width: .6),
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Row(
        children: [
          for (final o in opcoes)
            pw.Expanded(
              child: pw.Container(
                height: 12,
                alignment: pw.Alignment.center,
                color: o == escolhido ? _verdeSuave : _branco,
                child: pw.Text(
                  latin1Seguro(o),
                  style: _t(4.8, cor: o == escolhido ? _verdeEscuro : pdfTexto, negrito: o == escolhido),
                ),
              ),
            ),
        ],
      ),
    ),
    passo,
  ),
);

/// Recibo na lista: número, situação, cliente, valores e, com saldo, Receber e Cobrar.
pw.Widget _itemRecibo({
  required String codigo,
  required String cliente,
  required String valores,
  required bool quitado,
  int? passoReceber,
  int? passoCobrar,
}) => pw.Container(
  padding: const pw.EdgeInsets.fromLTRB(4, 3, 4, 3),
  margin: const pw.EdgeInsets.only(bottom: 3),
  decoration: const pw.BoxDecoration(
    color: _branco,
    border: pw.Border(bottom: pw.BorderSide(color: pdfBorda, width: .6)),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(codigo, style: _t(4.3, cor: pdfSecundario, negrito: true)),
          pw.Text(
            quitado ? 'Quitado' : 'Saldo pendente',
            style: _t(4.6, cor: quitado ? pdfPago : pdfPendente, negrito: true),
          ),
        ],
      ),
      pw.Text(latin1Seguro(cliente), style: _t(6, negrito: true)),
      pw.Text(latin1Seguro(valores), style: _t(4.8, cor: quitado ? pdfTexto : pdfPendente)),
      if (!quitado) ...[
        pw.SizedBox(height: 2),
        pw.Row(
          children: [
            pw.Expanded(child: _marcado(_pilula('Receber', _verdeSuave, _verdeEscuro), passoReceber)),
            pw.SizedBox(width: 3),
            pw.Expanded(child: _marcado(_pilula('Cobrar', _branco, pdfTexto), passoCobrar)),
          ],
        ),
      ],
    ],
  ),
);

pw.Widget _pilula(String texto, PdfColor fundo, PdfColor cor) => pw.Container(
  height: 11,
  alignment: pw.Alignment.center,
  decoration: pw.BoxDecoration(
    color: fundo,
    border: pw.Border.all(color: pdfBorda, width: .6),
    borderRadius: pw.BorderRadius.circular(3),
  ),
  child: pw.Text(texto, style: _t(4.8, cor: cor, negrito: true)),
);

/// Total / Pago / Falta, com Falta em âmbar enquanto houver saldo.
pw.Widget _resumo(String total, String pago, String falta, {int? passo}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 4),
  child: _marcado(
    pw.Column(
      children: [
        for (final (rotulo, valor, pendente) in [
          ('Total', total, false),
          ('Pago', pago, false),
          ('Falta', falta, true),
        ])
          pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 1.5),
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: pw.BoxDecoration(
              color: pendente ? pdfPendenteFundo : _branco,
              border: pw.Border.all(color: pdfBorda, width: .5),
              borderRadius: pw.BorderRadius.circular(2),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(rotulo, style: _t(5, cor: pdfSecundario)),
                pw.Text(latin1Seguro(valor), style: _t(5.3, cor: pendente ? pdfPendente : pdfTexto, negrito: true)),
              ],
            ),
          ),
      ],
    ),
    passo,
  ),
);

/// Caixa de marcar com texto (assinaturas, nota fiscal).
pw.Widget _marcar(String texto, bool marcado, {int? passo}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 4),
  child: _marcado(
    pw.Row(
      children: [
        pw.Container(
          width: 7,
          height: 7,
          decoration: pw.BoxDecoration(
            color: marcado ? _verde : _branco,
            border: pw.Border.all(color: marcado ? _verde : pdfSecundario, width: .7),
            borderRadius: pw.BorderRadius.circular(1.5),
          ),
        ),
        pw.SizedBox(width: 4),
        pw.Text(latin1Seguro(texto), style: _t(5.5)),
      ],
    ),
    passo,
  ),
);

/// Faixa de aviso (âmbar ou vermelha), como o lembrete de backup.
pw.Widget _aviso(String texto, {bool grave = false, int? passo}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 4),
  child: _marcado(
    pw.Container(
      padding: const pw.EdgeInsets.all(4),
      decoration: pw.BoxDecoration(
        color: grave ? _erroFundo : pdfPendenteFundo,
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Text(latin1Seguro(texto), style: _t(5, cor: grave ? _erro : pdfPendente, negrito: true)),
    ),
    passo,
  ),
);

/// Superfície com borda (uma seção da tela).
pw.Widget _superficie(List<pw.Widget> filhos) => pw.Container(
  margin: const pw.EdgeInsets.only(bottom: 4),
  padding: const pw.EdgeInsets.all(4),
  decoration: pw.BoxDecoration(
    color: _branco,
    border: pw.Border.all(color: pdfBorda, width: .6),
    borderRadius: pw.BorderRadius.circular(3),
  ),
  child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: filhos),
);

const _abas = ['Recibos', 'Clientes', 'Relatórios', 'Empresa', 'Ajustes'];

/// Barra de abas do app, com a aba atual em destaque.
pw.Widget _barraAbas(String atual, {int? passo}) => _marcado(
  pw.Container(
    padding: const pw.EdgeInsets.symmetric(vertical: 3),
    decoration: const pw.BoxDecoration(
      color: _branco,
      border: pw.Border(top: pw.BorderSide(color: pdfBorda, width: .6)),
    ),
    child: pw.Row(
      children: [
        for (final aba in _abas)
          pw.Expanded(
            child: pw.Column(
              children: [
                pw.Container(
                  width: 14,
                  height: 6,
                  decoration: pw.BoxDecoration(
                    color: aba == atual ? _verdeSuave : _branco,
                    borderRadius: pw.BorderRadius.circular(3),
                    border: pw.Border.all(color: aba == atual ? _verde : pdfSecundario, width: .6),
                  ),
                ),
                pw.SizedBox(height: 1.5),
                pw.Text(
                  latin1Seguro(aba),
                  style: _t(3.8, cor: aba == atual ? _verdeEscuro : pdfSecundario, negrito: aba == atual),
                ),
              ],
            ),
          ),
      ],
    ),
  ),
  passo,
);

/// Botão redondo "+" (novo recibo, novo cliente), no canto de baixo.
pw.Widget _mais({int? passo}) => pw.Align(
  alignment: pw.Alignment.centerRight,
  child: pw.SizedBox(
    width: passo == null ? 18 : 40,
    child: _marcado(
      pw.Container(
        width: 18,
        height: 18,
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(color: _verde, borderRadius: pw.BorderRadius.circular(4)),
        child: pw.Text('+', style: _t(11, cor: _branco, negrito: true)),
      ),
      passo,
    ),
  ),
);

/// O celular: moldura escura, barra de status e a tela do app com a barra de abas embaixo.
pw.Widget _celular(List<pw.Widget> tela, {String? aba, int? passoAba, String? titulo}) => pw.Container(
  width: 172,
  padding: const pw.EdgeInsets.all(5),
  decoration: pw.BoxDecoration(color: pdfTexto, borderRadius: pw.BorderRadius.circular(14)),
  child: pw.ClipRRect(
    horizontalRadius: 9,
    verticalRadius: 9,
    child: pw.Container(
      color: _canvas,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            height: 9,
            padding: const pw.EdgeInsets.symmetric(horizontal: 7),
            alignment: pw.Alignment.centerLeft,
            child: pw.Text('9:41', style: _t(4.5, negrito: true)),
          ),
          if (titulo != null)
            pw.Container(
              padding: const pw.EdgeInsets.fromLTRB(6, 2, 6, 4),
              child: pw.Text(latin1Seguro(titulo), style: _t(7, negrito: true)),
            ),
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(6, 2, 6, 4),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: tela),
          ),
          if (aba != null) _barraAbas(aba, passo: passoAba),
        ],
      ),
    ),
  ),
);

/// Folha que sobe de baixo (pagamento rápido, assinatura): a tela de trás fica escurecida.
pw.Widget _folha(List<pw.Widget> conteudo) => pw.Column(
  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
  children: [
    pw.Container(height: 26, color: const PdfColor.fromInt(0xFF9AA59F)), // tela de trás escurecida
    pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(5, 4, 5, 4),
      decoration: const pw.BoxDecoration(
        color: _branco,
        borderRadius: pw.BorderRadius.only(topLeft: pw.Radius.circular(6), topRight: pw.Radius.circular(6)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(
            child: pw.Container(width: 18, height: 2, margin: const pw.EdgeInsets.only(bottom: 4), color: pdfBorda),
          ),
          ...conteudo,
        ],
      ),
    ),
  ],
);

// ---------------------------------------------------------------------------------------------------
// Conteúdo. Dados sempre fictícios. Só caracteres Latin-1 (sem travessão, reticências ou aspas
// curvas): a Helvetica do PDF não tem outros.

/// Seção: título, texto antes, ilustração com os passos numerados ao lado e texto depois.
typedef _Secao = ({String titulo, List<String> antes, pw.Widget? tela, List<String> passos, List<String> depois});

_Secao _secao(
  String titulo, {
  List<String> antes = const [],
  pw.Widget? tela,
  List<String> passos = const [],
  List<String> depois = const [],
}) => (titulo: titulo, antes: antes, tela: tela, passos: passos, depois: depois);

List<_Secao> _secoes() => [
  _secao(
    'Para que serve o dPay',
    antes: [
      'O dPay organiza os recibos de transporte escolar: clientes (os responsáveis), recibos de cada parcela, pagamentos recebidos, cobranças pelo WhatsApp, assinaturas, PDFs, relatórios e o demonstrativo do Imposto de Renda. Tudo fica guardado no próprio celular e funciona sem internet.',
      'Como ler este manual: cada tela desenhada mostra números laranja com setas. Siga os números na ordem; ao lado, cada passo diz onde tocar e o que acontece.',
    ],
    tela: _celular(
      [
        _cab('DOCUMENTOS', 'Recibos', 'Consulte e edite os recibos.'),
        _itemRecibo(
          codigo: 'RECIBO 00012',
          cliente: 'Marta Lima',
          valores: 'Total R\$ 350,00 · Pago R\$ 150,00 · Falta R\$ 200,00',
          quitado: false,
        ),
        _itemRecibo(
          codigo: 'RECIBO 00011',
          cliente: 'Carlos Souza',
          valores: 'Total R\$ 300,00 · Pago R\$ 300,00',
          quitado: true,
        ),
        _mais(),
      ],
      aba: 'Recibos',
      passoAba: 1,
    ),
    passos: [
      '1. A barra de baixo tem cinco abas. Toque numa delas para trocar de tela:',
      '- Recibos: lista, busca, filtros, receber e cobrar.',
      '- Clientes: cadastro dos responsáveis e a ficha de cada um.',
      '- Relatórios: por cliente, por aluno e o IRPF.',
      '- Empresa: nome, CNPJ, logo e assinatura.',
      '- Ajustes (tela Configurações): tema claro ou escuro, mensagem de cobrança, backup, avisos de atualização, manual e suporte.',
    ],
  ),
  _secao(
    'Ativação da versão oficial',
    antes: [
      'Na primeira abertura, a versão oficial mostra só "Insira o código do aplicativo:". O código tem 16 letras e números (XXXX-XXXX-XXXX-XXXX) e é enviado pelo administrador ao realizar a compra. O botão ? explica isso na própria tela.',
      '- Conecte o celular a uma rede Wi-Fi, digite o código e toque em Ativar. Em dados móveis ou sem internet, o app avisa e não ativa.',
      '- Cada código vale para um único celular. Usado em outro aparelho, é recusado. Trocou de celular ou fez a restauração de fábrica? Peça ao administrador para liberar o código e ative de novo.',
      '- Depois de ativado, o app funciona sem internet. Ao atualizar o dPay por cima, a ativação e os dados são mantidos.',
      '- A versão de teste não pede código.',
    ],
  ),
  _secao(
    'Primeiros passos: sua empresa',
    tela: _celular([
      _cab('EMPRESA', 'Perfil da empresa'),
      _superficie([
        _campo('Nome da empresa *', 'Van Escolar Sol', passo: 1),
        _campo('CNPJ', '12.345.678/0001-90'),
        _campo('Telefone', '(11) 98765-4321'),
      ]),
      _superficie([
        _texto('Logo', cor: pdfTexto, negrito: true),
        _botao('Escolher imagem', cheio: false, passo: 2),
        _texto('Assinatura da empresa', cor: pdfTexto, negrito: true),
        _botao('Enviar imagem', cheio: false, passo: 3),
      ]),
      _botao('Salvar perfil', passo: 4),
    ], aba: 'Empresa'),
    passos: [
      '1. Na aba Empresa, digite o Nome da empresa (obrigatório). CNPJ e telefone são opcionais.',
      '2. Escolher imagem envia a logo (PNG, JPG ou WebP de até 5 MB). Ela sai no topo dos recibos e relatórios em PDF.',
      '3. Envie a assinatura em imagem ou desenhe com o dedo na área logo abaixo.',
      '4. Toque em Salvar perfil. Pronto: a empresa aparece em todos os documentos.',
    ],
  ),
  _secao(
    'Clientes',
    tela: _celular([
      _cab('CADASTRO', 'Novo cliente'),
      _campo('Nome *', 'Marta Lima', passo: 1),
      _campo('CPF', '123.456.789-09'),
      _campo('Telefone', '(11) 99876-5432', passo: 2),
      _campo('Endereço', 'Rua das Flores, 10'),
      _botao('Salvar cliente', passo: 3),
    ], titulo: 'Clientes'),
    passos: [
      'Na aba Clientes, toque no botão verde + no canto de baixo. Abre o cadastro:',
      '1. Digite o Nome do responsável.',
      '2. Informe o Telefone com DDD: ele é usado para cobrar e enviar resumos pelo WhatsApp.',
      '3. Toque em Salvar cliente.',
    ],
    depois: [
      '- Buscar clientes procura por nome, CPF, telefone ou endereço. Tocar num cliente abre a ficha com contato, valores em aberto, total pago e o histórico de recibos.',
      '- Cliente com recibos não pode ser excluído: o histórico financeiro é preservado.',
    ],
  ),
  _secao(
    'Criar um recibo',
    tela: _celular([
      _cab('DOCUMENTO', 'Novo recibo'),
      _campo('Cliente', 'Marta Lima', passo: 1),
      _campo('Parcela', 'da aluna Lia · Março de 2026', passo: 2),
      _botao('Usar item do catálogo', cheio: false, passo: 3),
      _campo('Valor total (R\$)', '350,00', passo: 3),
      _marcar('Recorrente mensal', true, passo: 4),
      _botao('Adicionar pagamento', cheio: false, passo: 4),
      _resumo('R\$ 350,00', 'R\$ 150,00', 'R\$ 200,00', passo: 5),
      _botao('Salvar recibo', passo: 6),
    ], titulo: 'Recibos'),
    passos: [
      'Na aba Recibos, toque no + verde. Depois:',
      '1. Escolha o Cliente (cadastre antes na aba Clientes).',
      '2. Marque "do aluno" ou "da aluna", digite o nome e escolha o mês e o ano. A descrição é sugerida sozinha.',
      '3. Digite o Valor total da parcela, ou toque em Usar item do catálogo para preencher descrição e valor de um serviço cadastrado em Ajustes.',
      '4. Marque Recorrente mensal para as mensalidades. Adicionar pagamento registra cada valor recebido: data, valor, forma (Pix, Dinheiro, Cheque, Cartão) e uma observação opcional.',
      '5. Total, Pago e Falta são calculados na hora. Falta aparece em âmbar enquanto houver saldo.',
      '6. Toque em Salvar recibo. Ele recebe um número (RECIBO 00001, 00002...).',
    ],
    depois: [
      'O valor pago é sempre a soma dos pagamentos, e um pagamento que passe do total é recusado. Recibos não são excluídos: corrija pelo Editar.',
      '- Recorrente mensal: no mês seguinte, a lista mostra o botão "Gerar recibos do mês (N)". Um toque cria, de uma vez, o recibo do novo mês de cada recorrente (mesmo cliente, aluno e valor, sem pagamentos). Nada é criado sozinho. Para encerrar, desmarque Recorrente mensal no recibo mais recente.',
    ],
  ),
  _secao(
    'Tela inicial: resumo, busca e filtros',
    tela: _celular([
      _cab('DOCUMENTOS', 'Recibos'),
      _aviso('Faça um backup: o último foi há 9 dias.', passo: 1),
      _superficie([
        _texto('Recebido em março: R\$ 1.250,00 · Em aberto e parciais: R\$ 600,00 · Atrasados: 2', tamanho: 5),
      ]),
      _campo('Buscar recibos', 'lia', passo: 2),
      _segmentos(['Todos', 'Em aberto', 'Parciais', 'Atrasados', 'Pagos'], 'Em aberto', passo: 3),
      _itemRecibo(
        codigo: 'RECIBO 00012',
        cliente: 'Marta Lima',
        valores: 'Total R\$ 350,00 · Pago R\$ 150,00 · Falta R\$ 200,00',
        quitado: false,
        passoReceber: 4,
        passoCobrar: 5,
      ),
    ], aba: 'Recibos'),
    passos: [
      '1. Lembrete de backup: aparece em âmbar depois de 7 dias sem backup e em vermelho depois de 30 (ou se nunca houve). Toque nele para ir direto ao backup.',
      '2. A busca procura por cliente, aluno, descrição, número do recibo (ex.: 12) ou CPF. Não precisa de acento.',
      '3. Filtre pela situação: Em aberto (ainda falta pagar), Parciais (já pagou uma parte), Atrasados (com saldo e parcela de um mês que já passou) ou Pagos.',
      '4. Receber abre o pagamento rápido (veja a próxima seção).',
      '5. Cobrar abre o WhatsApp do cliente com a sua mensagem de cobrança pronta.',
    ],
    depois: [
      '- Os filtros Cliente, Aluno, Ano da parcela e Nota fiscal ficam logo abaixo e se combinam com a busca.',
      '- O resumo do topo mostra o Recebido no mês (pagamentos com data no mês atual), o total Em aberto e parciais e quantos recibos estão Atrasados. Tocar em Em aberto ou Atrasados filtra a lista. Tudo se atualiza ao criar, receber ou editar um recibo.',
      '- Atrasado não usa data de vencimento: é o recibo com saldo cuja parcela (mês/ano) é anterior ao mês atual.',
    ],
  ),
  _secao(
    'Pagamento rápido ou parcial',
    tela: _celular([
      _itemRecibo(codigo: 'RECIBO 00012', cliente: 'Marta Lima', valores: 'Falta R\$ 200,00', quitado: false),
      _folha([
        _texto('Receber pagamento', tamanho: 7.5, cor: pdfTexto, negrito: true),
        _botao('Quitar R\$ 200,00', passo: 1),
        _campo('Valor (R\$)', '100,00', passo: 2),
        _campo('Observação (opcional)', 'pagou na escola', passo: 2),
        _resumo('R\$ 350,00', 'R\$ 250,00', 'R\$ 100,00', passo: 3),
        _botao('Registrar pagamento parcial', cheio: false, passo: 4),
      ]),
    ]),
    passos: [
      'Toque em Receber (na lista) ou em Receber pagamento (na visualização do recibo). Sobe uma folha:',
      '1. Quitar: um toque registra tudo o que falta, com a data de hoje. O recibo fica Quitado.',
      '2. Ou digite só o valor recebido agora, escolha a data, a forma de pagamento e, se quiser, uma observação (aparece no extrato, no PDF e no relatório).',
      '3. Pago e Falta mostram, na hora, como o recibo vai ficar.',
      '4. Registrar pagamento parcial grava. O recibo continua em aberto com o novo saldo.',
    ],
    depois: [
      'Recibo assinado não aceita pagamento: desmarque as assinaturas antes. Valor acima do que falta é recusado.',
    ],
  ),
  _secao(
    'Cobrança no WhatsApp com mensagem personalizada',
    tela: _celular([
      _cab('CONFIGURAÇÕES', 'Configurações'),
      _superficie([
        _marcado(
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              _texto('MENSAGEM DE COBRANÇA (WHATSAPP)', tamanho: 4.5, negrito: true),
              pw.Container(
                width: 9,
                height: 9,
                alignment: pw.Alignment.center,
                decoration: pw.BoxDecoration(
                  shape: pw.BoxShape.circle,
                  border: pw.Border.all(color: _verde, width: .8),
                ),
                child: pw.Text('?', style: _t(6, cor: _verde, negrito: true)),
              ),
            ],
          ),
          2,
        ),
        _campo('Modelo da mensagem', 'Olá, %primeiro_nome%! ... falta %falta%.', passo: 1),
        pw.Container(
          padding: const pw.EdgeInsets.all(3),
          margin: const pw.EdgeInsets.only(bottom: 4),
          color: _verdeSuave,
          child: pw.Text('Olá, Marta! ... falta R\$ 200,00.', style: _t(5, cor: _verdeEscuro)),
        ),
        _botoes('Salvar mensagem', 'Restaurar padrão', passo: 3),
      ]),
    ], aba: 'Ajustes'),
    passos: [
      'Na aba Ajustes (Configurações), em Mensagem de cobrança:',
      '1. Escreva a mensagem. As palavras entre % viram os dados do recibo na hora de enviar. A prévia verde mostra o resultado com dados de exemplo.',
      '2. O botão ? abre o guia com todas as variáveis e exemplos.',
      '3. Salvar mensagem grava. Restaurar padrão volta à mensagem pronta, educada, que já vem no app.',
      'Depois, em qualquer recibo com saldo, toque em Cobrar: o WhatsApp do cliente abre com a mensagem preenchida. É só conferir e enviar.',
    ],
    depois: [
      'Variáveis disponíveis:',
      for (final (nome, descricao, exemplo) in variaveisCobranca) '- $nome: $descricao (ex.: $exemplo).',
      'Recibos antigos sem parcela usam o mês em que foram criados. Uma variável escrita errado fica no texto como está, para você perceber.',
      'Dados de pagamento: preencha "Dados de pagamento (Pix)" na aba Empresa. A linha com %pix% leva esse texto e some da mensagem quando ele estiver vazio.',
      'Mensagem que já vem pronta:',
      ...modeloCobrancaPadrao.split('\n').map((l) => '    $l'),
    ],
  ),
  _secao(
    'Visualizar, enviar PDF, repetir e duplicar',
    tela: _celular([
      _superficie([
        _texto('Van Escolar Sol', tamanho: 7, cor: pdfTexto, negrito: true),
        _texto('RECIBO 00012 · Marta Lima'),
        _resumo('R\$ 350,00', 'R\$ 150,00', 'R\$ 200,00'),
      ]),
      _botao('Receber pagamento', passo: 1),
      _botao('Cobrar no WhatsApp', cheio: false, passo: 2),
      _botao('Enviar resumo no WhatsApp', cheio: false),
      _botoes('Compartilhar PDF', 'Salvar PDF', passo: 3),
      _botoes('Repetir próximo mês', 'Duplicar recibo', passo: 4),
    ], titulo: 'Recibo'),
    passos: [
      'Toque em Visualizar num recibo da lista.',
      '1. Receber pagamento: quitar ou lançar um valor parcial (só com saldo).',
      '2. Cobrar no WhatsApp: abre a conversa com a mensagem de cobrança. Enviar resumo manda número, parcela, total, pago e falta.',
      '3. Compartilhar PDF abre o menu do Android (WhatsApp, e-mail, Drive). Salvar PDF grava na pasta que você escolher.',
      '4. Repetir próximo mês cria o recibo do mês seguinte para o mesmo cliente e aluno. Duplicar recibo abre uma cópia do mesmo mês (sem pagamentos) para ajustar e salvar.',
    ],
  ),
  _secao(
    'Assinaturas',
    tela: _celular([
      _superficie([
        _texto('ASSINATURAS DESTE RECIBO', tamanho: 4.5, negrito: true),
        _marcar('Empresa assinou', true, passo: 1),
        _marcar('Cliente assinou', false, passo: 2),
      ]),
      _folha([
        _texto('Assinatura do cliente', tamanho: 7, cor: pdfTexto, negrito: true),
        pw.Container(
          height: 34,
          margin: const pw.EdgeInsets.only(bottom: 4),
          decoration: pw.BoxDecoration(
            color: _branco,
            border: pw.Border.all(color: pdfBorda, width: .6),
          ),
          child: pw.CustomPaint(
            painter: (canvas, tamanho) => canvas
              ..setStrokeColor(pdfTexto)
              ..setLineWidth(1)
              ..moveTo(12, 12)
              ..curveTo(30, 30, 40, 2, 58, 18)
              ..curveTo(70, 28, 84, 6, 100, 16)
              ..strokePath(),
          ),
        ),
        _botao('Salvar assinatura', passo: 3),
      ]),
    ]),
    passos: [
      '1. Empresa assinou usa a assinatura cadastrada na aba Empresa.',
      '2. Cliente assinou abre uma área para o cliente assinar com o dedo (há também a opção em tela cheia, na horizontal).',
      '3. Salvar assinatura grava o desenho no recibo e no PDF.',
      'Recibo assinado fica bloqueado: para editar ou receber, desmarque as assinaturas antes.',
    ],
  ),
  _secao(
    'Relatórios e Imposto de Renda',
    tela: _celular([
      _cab('ANÁLISE', 'Relatórios'),
      _segmentos(['Clientes', 'Alunos', 'Período', 'IRPF'], 'IRPF', passo: 1),
      _campo('Ano-calendário', '2026', passo: 2),
      _superficie([
        _texto('Total recebido no ano', cor: pdfSecundario),
        _texto('R\$ 9.400,00', tamanho: 9, cor: pdfTexto, negrito: true),
        _texto('Recebimentos por mês · Detalhamento por cliente com CPF'),
      ]),
      _botoes('Compartilhar PDF', 'Salvar PDF', passo: 3),
    ], aba: 'Relatórios'),
    passos: [
      '1. Escolha a visão: Clientes, Alunos, Período ou IRPF.',
      '2. Escolha o ano. Em Clientes e Alunos há também Filtros (período, forma, situação, nota fiscal).',
      '3. Gere o PDF para compartilhar ou salvar.',
    ],
    depois: [
      '- Clientes e Alunos mostram contratado, pago e em aberto, e um calendário de 12 meses (verde quitado, âmbar com saldo).',
      '- IRPF mostra o recebido no ano, mês a mês e por cliente com CPF, pronto para a declaração. Copiar resumo leva o texto para outro app.',
      '- Período: escolha De e Até. Mostra o recebido no período (pagamentos com data no intervalo), os recibos com parcela nesses meses (pagos, parciais e em aberto) e os totais. Exporte em PDF ou em CSV (planilha para Excel ou Planilhas Google), para compartilhar ou salvar.',
    ],
  ),
  _secao(
    'Ajustes: tema, catálogo, bloqueio, backup e suporte',
    tela: _celular([
      _cab('CONFIGURAÇÕES', 'Configurações'),
      _superficie([
        _texto('APARÊNCIA', tamanho: 4.5, negrito: true),
        _segmentos(['Claro', 'Escuro'], 'Escuro', passo: 1),
      ]),
      _superficie([
        _texto('BACKUP E RESTAURAÇÃO', tamanho: 4.5, negrito: true),
        _texto('Último backup exportado em 04/03/2026 · há 9 dias', cor: pdfPendente, negrito: true),
        _botao('Exportar backup', passo: 2),
        _botao('Compartilhar backup (WhatsApp, Drive...)', cheio: false, passo: 2),
        _botao('Restaurar backup', cheio: false, passo: 3),
      ]),
      _botao('Contatar suporte', passo: 4),
      _superficie([
        _texto('BLOQUEIO DO APP', tamanho: 4.5, negrito: true),
        _marcar('Pedir PIN ao abrir', true, passo: 5),
        _marcar('Usar digital ou rosto', true, passo: 5),
      ]),
    ], aba: 'Ajustes'),
    passos: [
      '1. Claro ou Escuro: o tema muda na hora em todas as telas e fica gravado.',
      '2. Exportar backup gera um .zip com os dados e as imagens e salva na pasta escolhida; Compartilhar backup envia o .zip pelo WhatsApp, Drive ou e-mail. A data do último backup fica verde até 7 dias, âmbar até 30 e vermelha depois. Passados 30 dias, um aviso discreto no topo de Ajustes oferece Compartilhar.',
      '3. Restaurar backup: escolha o arquivo e confira o resumo (quantos clientes, recibos, pagamentos e itens do catálogo ele tem, e quanto há hoje). Só depois de tocar em Restaurar os dados atuais são trocados; antes, o app guarda uma cópia do estado atual.',
      '4. Contatar suporte abre o WhatsApp do suporte com uma mensagem pronta. Se o WhatsApp não abrir, o app oferece abrir no navegador ou copiar o número.',
      '5. Bloqueio do app (opcional): crie um PIN de 4 a 6 números, pedido sempre que o app abre. Com digital ou rosto cadastrados no Android (10 ou mais novo), ligue Usar digital ou rosto. Não interfere na ativação.',
    ],
    depois: [
      '- Catálogo de serviços: cadastre serviços com descrição e valor padrão (ex.: Transporte integral, R\$ 450,00). No recibo novo, Usar item do catálogo preenche os dois.',
      '- Os dados ficam só neste celular: desinstalar o app ou perder o aparelho apaga tudo que não estiver num backup. Trocou de celular? Exporte no antigo, instale o dPay no novo e use Restaurar backup.',
    ],
  ),
  _secao(
    'Atualizações',
    antes: [
      '- Automático: às 10h, 15h e 19h, se o celular estiver no Wi-Fi, o dPay confere se há versão nova e avisa com uma notificação. Em dados móveis ou sem internet, nada é feito e o app continua funcionando offline. No Android 13 ou mais novo, permita as notificações (o app pergunta na primeira abertura; depois, use Permitir notificações na aba Ajustes).',
      '- Ao abrir o app: se houver versão nova, aparece um aviso pequeno "Atualização disponível". Toque em Ver para ir à aba Ajustes.',
      '- Manual: na aba Ajustes, em Sobre o app, toque em Verificar atualizações agora. Baixar APK abre o download; instale por cima da versão atual e os dados são mantidos.',
    ],
  ),
  _secao(
    'Este manual',
    antes: [
      'Abra na aba Ajustes > Manual do usuário. Deslize ou use as setas para trocar de página e faça pinça para ampliar. Salvar PDF guarda o manual na pasta que você escolher (por exemplo, Downloads); Compartilhar PDF envia pelo menu do Android.',
    ],
  ),
  _secao(
    'Versão de teste',
    antes: [
      'A versão de teste funciona por 7 dias a partir da primeira abertura. Sobre o app mostra quantos dias faltam.',
      '- Terminado o prazo, um aviso aparece no topo de todas as abas e o app deixa de aceitar alterações. Continua possível consultar, gerar PDFs, enviar pelo WhatsApp e exportar o backup.',
      '- Para continuar, instale a versão oficial por cima. Na primeira abertura, ela pergunta se você quer manter os dados do teste ou recomeçar do zero.',
      '- O prazo do teste vai junto no backup: restaurar um backup não reinicia o prazo.',
    ],
  ),
  _secao(
    'Dúvidas frequentes',
    antes: [
      '- "Desmarque as assinaturas antes de alterar este recibo": o recibo está assinado; desmarque na visualização.',
      '- "O pagamento passa do que falta": o valor digitado é maior que o saldo; use Quitar ou um valor menor.',
      '- Cobrar está desativado ou não abre: cadastre o telefone do cliente com DDD.',
      '- "Este cliente tem recibos vinculados": clientes com recibos não podem ser excluídos.',
      '- Não recebo o aviso de atualização: confira o Wi-Fi nos horários e se as notificações do dPay estão permitidas.',
      '- "Este código já foi ativado em outro aparelho": cada código ativa um único celular; fale com o administrador.',
      '- Esqueci o PIN: na tela do PIN, toque em Esqueci o PIN e digite o código de ativação deste aparelho; o bloqueio é desligado. Na versão de teste, é preciso limpar os dados do app nas configurações do Android.',
    ],
  ),
];

/// Manual do usuário em A4, no visual dos recibos, com as telas do app desenhadas (sem prints).
/// Gerado na hora: sempre descreve a versão instalada.
Future<Uint8List> gerarManualPdf() {
  final documento = pw.Document(title: 'Manual do dPay-mobile', author: 'dPay');
  const corpo = pw.TextStyle(fontSize: 10.5, color: pdfTexto, lineSpacing: 2);

  pw.Widget bloco(String texto) {
    if (texto.startsWith('    ')) {
      // linha da mensagem pronta, em destaque
      return pw.Container(
        color: _verdeSuave,
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        child: pw.Text(latin1Seguro(texto.trim()), style: const pw.TextStyle(fontSize: 10, color: _verdeEscuro)),
      );
    }
    final passo = RegExp(r'^(\d+)\. ').firstMatch(texto);
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 5),
      child: switch ((texto.startsWith('- '), passo)) {
        (true, _) => pw.Bullet(
          text: latin1Seguro(texto.substring(2)),
          style: corpo,
          bulletColor: _verde,
          bulletSize: 3.5,
          margin: const pw.EdgeInsets.only(left: 4),
        ),
        (_, final RegExpMatch m) => pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _numero(int.parse(m[1]!), tamanho: 13),
            pw.SizedBox(width: 6),
            pw.Expanded(child: pw.Text(latin1Seguro(texto.substring(m.end)), style: corpo)),
          ],
        ),
        _ => pw.Text(latin1Seguro(texto), style: corpo),
      },
    );
  }

  // Uma Row não quebra entre páginas (uma Column, sim): o que está dentro vai inteiro para a próxima.
  pw.Widget juntos(List<pw.Widget> filhos) => pw.Row(
    children: [
      pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: filhos),
      ),
    ],
  );

  pw.Widget titulo(String texto) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 10, bottom: 6),
    child: pw.Text(
      latin1Seguro(texto),
      style: const pw.TextStyle(fontSize: 14, color: _verde, fontWeight: pw.FontWeight.bold),
    ),
  );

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
          style: const pw.TextStyle(fontSize: 9, color: _verde, fontWeight: pw.FontWeight.bold, letterSpacing: 1),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'dPay-mobile',
          style: const pw.TextStyle(fontSize: 24, color: pdfTexto, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          'Recibos de transporte escolar no celular, sem internet. Versão $versaoApp.',
          style: const pw.TextStyle(fontSize: 11, color: pdfSecundario),
        ),
        pw.Divider(color: pdfBorda, height: 24),
        for (final s in _secoes()) ...[
          if (s.tela == null) ...[
            juntos([titulo(s.titulo), bloco(s.antes.first)]),
            for (final b in s.antes.skip(1)) bloco(b),
          ],
          if (s.tela != null)
            // Título, tela e passos não se separam: vão juntos para a página seguinte se não couberem.
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: juntos([
                titulo(s.titulo),
                for (final b in s.antes) bloco(b),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    s.tela!,
                    pw.SizedBox(width: 16),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [for (final p in s.passos) bloco(p)],
                      ),
                    ),
                  ],
                ),
              ]),
            ),
          for (final b in s.depois) bloco(b),
        ],
      ],
    ),
  );
  return documento.save();
}
