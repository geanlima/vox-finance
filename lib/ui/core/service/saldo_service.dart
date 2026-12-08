import 'package:sqflite/sqflite.dart';

/// Quanto ha hoje numa conta, e de onde esse numero veio.
class SaldoDaConta {
  final int idConta;
  final String descricao;
  final double saldoInicial;
  final double entradas;
  final double saidas;

  const SaldoDaConta({
    required this.idConta,
    required this.descricao,
    required this.saldoInicial,
    required this.entradas,
    required this.saidas,
  });

  double get saldo => saldoInicial + entradas - saidas;

  /// Se a conta so tem o que o usuario informou, sem movimento ainda.
  bool get semMovimento => entradas == 0 && saidas == 0;
}

/// O mes em tres numeros: o que entrou, o que saiu e o que sobrou.
class ResumoDoMes {
  final double entrou;
  final double saiu;
  final double previstoAReceber;
  final double aPagar;

  const ResumoDoMes({
    required this.entrou,
    required this.saiu,
    required this.previstoAReceber,
    required this.aPagar,
  });

  double get sobrou => entrou - saiu;

  /// O que sobraria se tudo que esta previsto acontecesse como esperado.
  double get sobrariaNoFim => (entrou + previstoAReceber) - (saiu + aPagar);
}

const int _tipoReceita = 0;
const int _tipoDespesa = 1;

/// Saldo de cada conta bancaria, calculado a partir dos lancamentos.
///
/// So entra o que ja foi liquidado (`pago = 1`). Uma receita prevista -- o
/// salario que o aplicativo lanca na virada do mes e que ainda nao caiu --
/// nao esta na conta, e some-la faria o saldo dizer que o dinheiro existe.
///
/// Compra no credito tambem nao mexe aqui: ela sai da conta no dia em que a
/// fatura e paga, e o pagamento da fatura e um lancamento proprio.
Future<List<SaldoDaConta>> saldosDasContas(
  DatabaseExecutor db, {
  bool somenteAtivas = true,
}) async {
  final contas = await db.query(
    'conta_bancaria',
    columns: ['id', 'descricao', 'saldo_inicial'],
    where: somenteAtivas ? 'ativa = 1' : null,
    orderBy: 'descricao',
  );
  if (contas.isEmpty) return const [];

  // Uma consulta so para todas as contas: uma por conta multiplicaria as idas
  // ao banco a cada abertura da tela, sem ganho nenhum de clareza.
  final movimento = await db.rawQuery(
    '''
    SELECT
      id_conta,
      SUM(CASE WHEN tipo_movimento = ? THEN valor ELSE 0 END) AS entradas,
      SUM(CASE WHEN tipo_movimento = ? THEN valor ELSE 0 END) AS saidas
    FROM lancamentos
    WHERE id_conta IS NOT NULL AND pago = 1
    GROUP BY id_conta
    ''',
    [_tipoReceita, _tipoDespesa],
  );

  final porConta = <int, ({double entradas, double saidas})>{
    for (final linha in movimento)
      if (linha['id_conta'] != null)
        linha['id_conta'] as int: (
          entradas: (linha['entradas'] as num?)?.toDouble() ?? 0,
          saidas: (linha['saidas'] as num?)?.toDouble() ?? 0,
        ),
  };

  return [
    for (final conta in contas)
      if (conta['id'] != null)
        SaldoDaConta(
          idConta: conta['id'] as int,
          descricao: (conta['descricao'] as String?) ?? '',
          saldoInicial: (conta['saldo_inicial'] as num?)?.toDouble() ?? 0,
          entradas: porConta[conta['id'] as int]?.entradas ?? 0,
          saidas: porConta[conta['id'] as int]?.saidas ?? 0,
        ),
  ];
}

/// Soma dos saldos, que e a resposta a "quanto eu tenho".
double somaDosSaldos(List<SaldoDaConta> saldos) =>
    saldos.fold(0.0, (total, s) => total + s.saldo);

/// O que entrou, saiu e sobrou no mes de [referencia].
///
/// Separa o realizado do previsto de proposito. Juntar os dois num numero so
/// daria um "sobrou" que conta dinheiro que ainda nao se moveu -- e o usuario
/// tomaria decisao em cima dele.
Future<ResumoDoMes> resumoDoMes(
  DatabaseExecutor db,
  DateTime referencia,
) async {
  final inicio = DateTime(referencia.year, referencia.month, 1);
  final fim = DateTime(referencia.year, referencia.month + 1, 1);
  final de = inicio.millisecondsSinceEpoch;
  final ate = fim.millisecondsSinceEpoch;

  final linhas = await db.rawQuery(
    '''
    SELECT
      SUM(CASE WHEN tipo_movimento = ? AND pago = 1 THEN valor ELSE 0 END)
        AS entrou,
      SUM(CASE WHEN tipo_movimento = ? AND pago = 1 THEN valor ELSE 0 END)
        AS saiu,
      SUM(CASE WHEN tipo_movimento = ? AND pago = 0 THEN valor ELSE 0 END)
        AS a_receber
    FROM lancamentos
    WHERE data_hora >= ? AND data_hora < ?
    ''',
    [_tipoReceita, _tipoDespesa, _tipoReceita, de, ate],
  );

  final linha = linhas.isNotEmpty ? linhas.first : const <String, Object?>{};

  // O que falta pagar vem de `conta_pagar`, e nao dos lancamentos: a despesa
  // fixa e a parcela do mes vivem la ate serem quitadas, e so entao viram
  // lancamento. Somar os dois contaria a mesma conta duas vezes.
  final pendentes = await db.rawQuery(
    '''
    SELECT SUM(valor) AS a_pagar
    FROM conta_pagar
    WHERE pago = 0 AND data_vencimento >= ? AND data_vencimento < ?
    ''',
    [de, ate],
  );

  double numero(Map<String, Object?> m, String chave) =>
      (m[chave] as num?)?.toDouble() ?? 0;

  return ResumoDoMes(
    entrou: numero(linha, 'entrou'),
    saiu: numero(linha, 'saiu'),
    previstoAReceber: numero(linha, 'a_receber'),
    aPagar: pendentes.isNotEmpty ? numero(pendentes.first, 'a_pagar') : 0,
  );
}
