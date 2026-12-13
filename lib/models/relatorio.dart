import '../db/database.dart';
import '../shared/money.dart';
import '../shared/transport_description.dart';
import '../shared/validation.dart';
import 'pagamento.dart';

/// Um valor em centavos separado pela nota fiscal do recibo.
class TotaisNf {
  int comNf = 0;
  int semNf = 0;
  int get total => comNf + semNf;

  void somar(bool notaFiscal, int centavos) {
    if (notaFiscal) {
      comNf += centavos;
    } else {
      semNf += centavos;
    }
  }
}

// ---- Demonstrativo IRPF (annualTaxRepository do desktop) ----

class MesIrpf {
  MesIrpf(this.mes);
  final int mes; // 1 a 12
  final recebido = TotaisNf();
  int pagamentos = 0;
}

class ClienteIrpf {
  ClienteIrpf(this.id, this.nome, this.cpf);
  final int id;
  final String nome;
  final String cpf; // só dígitos
  final recebido = TotaisNf();
  final contratado = TotaisNf();
  final pendente = TotaisNf();
  final recibos = <int>{};
  int pagamentos = 0;
}

class DemonstrativoIrpf {
  DemonstrativoIrpf(this.ano, this.anosDisponiveis);
  final int ano;
  final List<int> anosDisponiveis; // mais recente primeiro
  final contratado = TotaisNf(); // pelo ano da parcela
  final recebido = TotaisNf(); // pela data do pagamento
  final pendente = TotaisNf(); // saldo atual dos recibos com parcela no ano
  final meses = [for (var m = 1; m <= 12; m++) MesIrpf(m)];
  List<ClienteIrpf> clientes = []; // maior recebido primeiro
  int recibos = 0;

  /// Texto do "Copiar resumo" (buildSummaryText do desktop, sem o valor pago sem extrato).
  String get resumo {
    String nf(TotaisNf t) => 'com NF ${formatCurrency(t.comNf)} | sem NF ${formatCurrency(t.semNf)}';
    return [
      'dPay — Demonstrativo anual para conferência do IRPF',
      'Ano-calendário: $ano',
      'Contratado e saldo agrupados pela referência da parcela; recebimentos pela data do pagamento.',
      'Total contratado no ano: ${formatCurrency(contratado.total)}',
      'Contratado com nota fiscal: ${formatCurrency(contratado.comNf)}',
      'Contratado sem nota fiscal: ${formatCurrency(contratado.semNf)}',
      'Total recebido no ano: ${formatCurrency(recebido.total)}',
      'Recebido com nota fiscal: ${formatCurrency(recebido.comNf)}',
      'Recebido sem nota fiscal: ${formatCurrency(recebido.semNf)}',
      'Saldo pendente atual dos recibos do ano: ${formatCurrency(pendente.total)}',
      'Pendente com nota fiscal: ${formatCurrency(pendente.comNf)}',
      'Pendente sem nota fiscal: ${formatCurrency(pendente.semNf)}',
      'Clientes: ${clientes.length} | Recibos: $recibos',
      '',
      'Recebimentos por mês:',
      for (final m in meses)
        '${mesesParcela[m.mes - 1].substring(0, 3)} — ${nf(m.recebido)} | '
            'total ${formatCurrency(m.recebido.total)} (${m.pagamentos} pagamentos)',
      '',
      'Detalhamento por cliente/pagador:',
      for (final c in clientes)
        '${c.nome} — CPF ${c.cpf.isEmpty ? 'não informado' : maskCpf(c.cpf)} | '
            'Recebido ${nf(c.recebido)} | Contratado ${nf(c.contratado)} | '
            '${c.recibos.length} recibos | ${c.pagamentos} pagamentos',
      '',
    ].join('\n');
  }
}

// ---- Relatório por cliente (customerReportRepository do desktop) ----

const situacoesRelatorio = {'todos': 'Todas', 'quitado': 'Quitados', 'pendente': 'Com saldo pendente'};
const notasFiscaisRelatorio = {'todas': 'Todas', 'com': 'Com nota fiscal', 'sem': 'Sem nota fiscal'};

class FiltrosRelatorio {
  const FiltrosRelatorio({
    required this.anoParcela,
    this.clienteIds = const {},
    this.alunos = const {},
    this.limite,
    this.dataInicio,
    this.dataFim,
    this.forma = 'Todas',
    this.situacao = 'todos',
    this.notaFiscal = 'todas',
  });

  final int anoParcela;
  final Set<int> clienteIds; // vazio = todos
  final Set<String> alunos; // chaves de chaveAluno; vazio = todos
  final int? limite; // null = sem limite; não vale com clientes ou alunos selecionados
  final String? dataInicio; // 'YYYY-MM-DD'
  final String? dataFim;
  final String forma; // 'Todas' ou uma de formasPagamento
  final String situacao; // chave de situacoesRelatorio
  final String notaFiscal; // chave de notasFiscaisRelatorio

  /// A seleção ganha do limite: com clientes ou alunos escolhidos, todos eles aparecem.
  bool get temSelecao => clienteIds.isNotEmpty || alunos.isNotEmpty;
  int? get limiteAplicado => temSelecao ? null : limite;

  /// Período dos pagamentos, como a linha "Pagamentos: …" do desktop.
  String get descricaoPeriodo {
    String data(String? d) => d == null ? '…' : dataBr(d);
    return dataInicio == null && dataFim == null
        ? 'Pagamentos: todo o histórico'
        : 'Pagamentos: ${data(dataInicio)} a ${data(dataFim)}';
  }

  /// O resumo dos filtros, igual na tela e no PDF.
  String get descricaoFiltros => [
    clienteIds.isEmpty ? 'Todos os clientes' : '${clienteIds.length} cliente(s) selecionado(s)',
    if (alunos.isNotEmpty) '${alunos.length} aluno(s) selecionado(s)',
    if (limiteAplicado != null) 'Top $limiteAplicado por valor pago',
    'Forma: $forma',
    'Situação: ${situacoesRelatorio[situacao]}',
    'Nota fiscal: ${notasFiscaisRelatorio[notaFiscal]}',
  ].join(' · ');

  /// Filtros além do ano da parcela, para o botão "Filtros (n)".
  int get ativos => [
    clienteIds.isNotEmpty,
    alunos.isNotEmpty,
    limite != null,
    dataInicio != null,
    dataFim != null,
    forma != 'Todas',
    situacao != 'todos',
    notaFiscal != 'todas',
  ].where((a) => a).length;
}

class ReciboRelatorio {
  ReciboRelatorio({
    required this.id,
    required this.clienteId,
    required this.clienteNome,
    required this.clienteCpf,
    required this.aluno,
    required this.descricao,
    required this.criadoEm,
    required this.valorTotal,
    required this.notaFiscal,
    required this.parcelaMes,
    required this.parcelaAno,
    required this.pagamentos,
  }) : valorPago = pagamentos.fold(0, (soma, p) => soma + p.valor);

  final int id;
  final int clienteId;
  final String clienteNome;
  final String clienteCpf;
  final String aluno; // '' quando o recibo não tem aluno
  final String descricao;
  final DateTime criadoEm; // local
  final int valorTotal;
  final int valorPago; // soma de todos os pagamentos do recibo
  final bool notaFiscal;
  final int parcelaMes; // recibos sem parcela (antes da v2) usam o mês e o ano de criado_em
  final int parcelaAno;
  final List<Pagamento> pagamentos;
  List<Pagamento> pagamentosFiltrados = const []; // os que passam pelos filtros de data e forma

  int get falta => valorTotal > valorPago ? valorTotal - valorPago : 0;
}

enum SituacaoMes { quitado, pendente, semRecibo }

/// Um aluno é o nome normalizado dentro do responsável: irmãos ficam separados, e "Pedro" de dois
/// responsáveis diferentes são alunos diferentes.
String chaveAluno(int clienteId, String aluno) => '$clienteId|${normalizarNome(aluno.trim())}';

/// Minúsculas e sem acento, para comparar e ordenar nomes (o localeCompare pt-BR do desktop).
String normalizarNome(String s) => s.toLowerCase().split('').map((c) => acentos[c] ?? c).join();

const alunoNaoInformado = 'Aluno não informado';

/// Um aluno disponível para o filtro, com o responsável.
typedef AlunoRelatorio = ({String chave, String nome, int clienteId, String clienteNome});

/// Grupo do relatório: um cliente ou, na visão por aluno, um aluno com o responsável.
class GrupoCliente {
  GrupoCliente(this.clienteId, this.nome, this.cpf, {this.aluno});
  final int clienteId;
  final String nome; // cliente (responsável)
  final String cpf;
  final String? aluno; // só na visão por aluno; '' = não informado

  /// Cabeçalho do grupo: o cliente, ou o aluno com o responsável embaixo.
  String get titulo => aluno == null ? nome : (aluno!.isEmpty ? alunoNaoInformado : aluno!);
  String get subtitulo {
    final cpfFormatado = cpf.isEmpty ? '' : 'CPF ${maskCpf(cpf)}';
    if (aluno == null) return cpfFormatado;
    return ['Responsável: $nome', if (cpfFormatado.isNotEmpty) cpfFormatado].join(' · ');
  }

  final recibos = <ReciboRelatorio>[];
  List<SituacaoMes> meses = List.filled(12, SituacaoMes.semRecibo);
}

class RelatorioClientes {
  RelatorioClientes(this.filtros, {this.porAluno = false});
  final FiltrosRelatorio filtros;
  final bool porAluno;
  final grupos = <GrupoCliente>[];
  final contratado = TotaisNf();
  final pagoNoPeriodo = TotaisNf();
  final emAberto = TotaisNf();
}
