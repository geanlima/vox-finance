import 'package:vox_finance/ui/data/models/conta_pagar.dart';
import 'package:vox_finance/ui/data/models/despesa_fixa.dart';

/// Situação da despesa fixa em um mês de referência (conta FIXA_* no `conta_pagar`).
enum DespesaFixaSituacaoMes {
  /// Tem conta no mês e está paga.
  quitado,

  /// Tem conta no mês e ainda não paga.
  pendente,

  /// Não há conta gerada para o mês (ex.: manual sem lançamento).
  semLancamento,

  /// Cadastro inativo (não entra nos totais do mês).
  inativa,
}

class DespesaFixaMesLinha {
  final DespesaFixa fixa;
  final ContaPagar? conta;

  const DespesaFixaMesLinha({required this.fixa, this.conta});

  DespesaFixaSituacaoMes get situacao {
    if (!fixa.ativo) {
      return DespesaFixaSituacaoMes.inativa;
    }
    if (conta == null) return DespesaFixaSituacaoMes.semLancamento;
    if (conta!.pago) return DespesaFixaSituacaoMes.quitado;
    return DespesaFixaSituacaoMes.pendente;
  }

  /// Valor exibido para o mês (conta ou cadastro).
  double get valorReferencia => conta?.valor ?? fixa.valor;

  /// Quanto se esperava pagar neste mês.
  ///
  /// Prefere o previsto guardado na conta ao valor do cadastro: o cadastro
  /// muda com o tempo, e usá-lo faria um mês antigo exibir uma diferença que
  /// nunca existiu. O cadastro só entra quando não há conta — mês que ainda
  /// não foi gerado — ou em conta anterior à v68, que não tem previsão.
  double get valorPrevistoMes =>
      conta?.valorPrevisto ?? conta?.valor ?? fixa.valor;

  /// Quanto saiu de fato, e só depois de pago.
  ///
  /// Antes do pagamento não existe valor pago: o que a conta carrega é a
  /// previsão, e mostrá-la como "pago" seria mentira.
  double? get valorPagoMes =>
      (conta != null && conta!.pago) ? conta!.valor : null;

  /// O que o mês custou a mais (positivo) ou a menos (negativo) que o previsto.
  ///
  /// Nulo quando não há o que comparar — mês em aberto — e também quando os
  /// dois valores batem, que é o caso comum. Assim a tela só precisa perguntar
  /// se há diferença, em vez de comparar centavos por conta própria.
  double? get diferencaDoMes {
    final pago = valorPagoMes;
    if (pago == null) return null;

    final diferenca = pago - valorPrevistoMes;

    // Meio centavo de tolerância: a conta vem de ponto flutuante e um resto
    // de 0,0000001 não é um juro que alguém pagou.
    return diferenca.abs() < 0.005 ? null : diferenca;
  }
}

class ResumoDespesasFixasMes {
  final DateTime mesReferencia;
  final List<DespesaFixaMesLinha> linhas;
  final double totalPago;
  final double totalPendente;

  const ResumoDespesasFixasMes({
    required this.mesReferencia,
    required this.linhas,
    required this.totalPago,
    required this.totalPendente,
  });

  double get totalMes => totalPago + totalPendente;
}
