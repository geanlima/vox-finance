import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/core/enum/forma_pagamento.dart';
import 'package:vox_finance/ui/core/service/renda_fixa_service.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';

/// Prefixo do grupo da conta gerada por uma despesa fixa.
///
/// Repetido aqui, e nao importado do repositorio de despesas fixas, porque
/// aquele abre o banco sozinho e arrastaria `path_provider` para dentro do
/// teste.
const String kGrupoDespesaFixa = 'FIXA';

/// Prefixo do grupo da conta que controla o vencimento de uma fatura.
const String kGrupoFaturaCartao = 'FATURA';

/// Um mes do horizonte projetado.
class MesPrevisto {
  /// Primeiro dia do mes, para a tela formatar como quiser.
  final DateTime mes;
  final double entradas;
  final double saidas;

  /// Soma dos saldos deste mes e dos anteriores do horizonte.
  final double acumulado;

  const MesPrevisto({
    required this.mes,
    required this.entradas,
    required this.saidas,
    required this.acumulado,
  });

  double get saldo => entradas - saidas;

  /// O mes fecha no vermelho: sai mais do que entra.
  ///
  /// E o unico motivo pelo qual esta tela existe, entao e um conceito nomeado
  /// e nao uma comparacao solta espalhada pela interface.
  bool get negativo => saldo < 0;
}

/// O horizonte inteiro, mais o que ficou para tras.
class PrevisaoFluxoCaixa {
  final List<MesPrevisto> meses;

  /// Contas e faturas nao pagas que venceram antes do primeiro mes.
  ///
  /// Fica fora da tabela de propriedade: somadas ao primeiro mes, inflariam um
  /// mes que nao tem culpa, e escondidas de vez fariam a tela mentir sobre
  /// quanto o usuario deve. Entao viram um numero com nome proprio.
  final double vencidoEmAberto;

  const PrevisaoFluxoCaixa({
    required this.meses,
    required this.vencidoEmAberto,
  });

  double get totalEntradas =>
      meses.fold<double>(0, (soma, m) => soma + m.entradas);

  double get totalSaidas => meses.fold<double>(0, (soma, m) => soma + m.saidas);

  double get saldoFinal => meses.isEmpty ? 0 : meses.last.acumulado;

  /// Primeiro mes que fecha negativo, quando existe: e o alerta da tela.
  MesPrevisto? get primeiroMesNegativo {
    for (final m in meses) {
      if (m.negativo) return m;
    }
    return null;
  }
}

/// Projeta entradas, saidas e saldo dos proximos [meses] meses a partir de
/// [referencia].
///
/// Recebe o banco por parametro, e nao o abre, pelo mesmo motivo de
/// `limparHistoricoAnteriorA`: `DatabaseInitializer` depende de
/// `path_provider` e nao sobe em teste.
///
/// **Nada e inventado.** Todo numero sai de um registro que o usuario ja
/// criou. O que a funcao faz de verdade e escolher, para cada mes, qual das
/// varias representacoes do mesmo dinheiro vale -- porque este banco guarda a
/// mesma obrigacao em mais de uma tabela.
///
/// **Cartao de credito.** Uma compra parcelada no credito vira parcelas em
/// `conta_pagar`, entra no total da `fatura_cartao` do ciclo e ainda ganha uma
/// conta sintetica `FATURA_%` para controlar o vencimento. Somar os tres
/// contaria a mesma compra tres vezes. O que de fato sai da conta no dia e o
/// valor da fatura, entao por cartao e por mes vale a primeira fonte que
/// existir, nesta ordem: `fatura_cartao`, a conta `FATURA_%`, e por ultimo as
/// parcelas soltas -- que so respondem pelos meses a frente, onde a fatura
/// ainda nao foi fechada.
///
/// **Despesa fixa e renda fixa.** As duas se lancam sozinhas, uma vez por mes,
/// com grupo previsivel (`FIXA_<id>_<anoMes>` e `RENDA_<id>_<anoMes>`). Nos
/// meses ja gerados o registro manda; nos meses a frente, que ninguem gerou
/// ainda, a projecao vem do cadastro. A chave do grupo e o que permite dizer
/// qual dos dois casos e cada mes, sem contar duas vezes.
Future<PrevisaoFluxoCaixa> projetarFluxoCaixa(
  DatabaseExecutor db, {
  required DateTime referencia,
  int meses = 6,
}) async {
  final primeiroMes = DateTime(referencia.year, referencia.month, 1);
  final quantidade = meses < 1 ? 1 : meses;

  final inicioHorizonte = primeiroMes.millisecondsSinceEpoch;

  final fixasGeradas = await _gruposExistentes(
    db,
    'SELECT DISTINCT grupo_parcelas FROM conta_pagar '
    'WHERE grupo_parcelas LIKE ?',
    ['${kGrupoDespesaFixa}_%'],
  );
  final rendasGeradas = await _gruposExistentes(
    db,
    'SELECT DISTINCT grupo_parcelas FROM lancamentos '
    'WHERE grupo_parcelas LIKE ?',
    ['${kGrupoRendaFixa}_%'],
  );

  final despesasFixas = await db.query(
    'despesas_fixas',
    columns: const ['id', 'valor'],
    where: 'ativo = 1 AND gerar_automatico = 1 AND valor > 0',
  );
  final fontesFixas = await db.query(
    'fontes_renda',
    columns: const ['id', 'valor_base'],
    where: 'ativa = 1 AND fixa = 1 AND valor_base > 0',
  );

  final lista = <MesPrevisto>[];
  var acumulado = 0.0;

  for (var i = 0; i < quantidade; i++) {
    final mes = DateTime(primeiroMes.year, primeiroMes.month + i, 1);
    final inicio = mes.millisecondsSinceEpoch;
    final fim =
        DateTime(mes.year, mes.month + 1, 1).millisecondsSinceEpoch;
    final anoMes = _anoMes(mes);

    final saidas =
        await _contasSemCartao(db, inicio, fim) +
        await _cartoesDoMes(db, inicio, fim) +
        _fixasNaoGeradas(despesasFixas, fixasGeradas, anoMes);

    final entradas =
        await _receitasLancadas(db, inicio, fim) +
        _rendasNaoGeradas(fontesFixas, rendasGeradas, anoMes);

    acumulado += entradas - saidas;
    lista.add(
      MesPrevisto(
        mes: mes,
        entradas: entradas,
        saidas: saidas,
        acumulado: acumulado,
      ),
    );
  }

  return PrevisaoFluxoCaixa(
    meses: lista,
    vencidoEmAberto: await _vencidoAntesDe(db, inicioHorizonte),
  );
}

/// Contas em aberto do mes que nao passam pela fatura de um cartao.
///
/// Parcelas no credito e a conta sintetica da fatura ficam de fora de
/// proposito: quem responde por elas e [_cartoesDoMes].
Future<double> _contasSemCartao(
  DatabaseExecutor db,
  int inicio,
  int fim,
) async {
  return _somar(
    db,
    'SELECT SUM(valor) AS total FROM conta_pagar '
    'WHERE pago = 0 AND data_vencimento >= ? AND data_vencimento < ? '
    'AND (forma_pagamento IS NULL OR forma_pagamento != ?) '
    'AND (grupo_parcelas IS NULL OR grupo_parcelas NOT LIKE ?)',
    [inicio, fim, FormaPagamento.credito.index, '${kGrupoFaturaCartao}_%'],
  );
}

/// Quanto cada cartao cobra no mes, sem contar a mesma compra duas vezes.
Future<double> _cartoesDoMes(
  DatabaseExecutor db,
  int inicio,
  int fim,
) async {
  final faturas = await _porCartao(
    db,
    'SELECT id_cartao, SUM(valor_total) AS total FROM fatura_cartao '
    'WHERE pago = 0 AND data_vencimento >= ? AND data_vencimento < ? '
    'GROUP BY id_cartao',
    [inicio, fim],
  );
  final contasDeFatura = await _porCartao(
    db,
    'SELECT id_cartao, SUM(valor) AS total FROM conta_pagar '
    'WHERE pago = 0 AND data_vencimento >= ? AND data_vencimento < ? '
    'AND grupo_parcelas LIKE ? '
    'GROUP BY id_cartao',
    [inicio, fim, '${kGrupoFaturaCartao}_%'],
  );
  final parcelas = await _porCartao(
    db,
    'SELECT id_cartao, SUM(valor) AS total FROM conta_pagar '
    'WHERE pago = 0 AND data_vencimento >= ? AND data_vencimento < ? '
    'AND forma_pagamento = ? '
    'AND (grupo_parcelas IS NULL OR grupo_parcelas NOT LIKE ?) '
    'GROUP BY id_cartao',
    [inicio, fim, FormaPagamento.credito.index, '${kGrupoFaturaCartao}_%'],
  );

  final cartoes = <int>{
    ...faturas.keys,
    ...contasDeFatura.keys,
    ...parcelas.keys,
  };

  var total = 0.0;
  for (final cartao in cartoes) {
    // A ordem e a precedencia: a fatura fechada e a palavra final sobre o mes,
    // a conta sintetica cobre o caso de a fatura nao ter sido salva, e as
    // parcelas sobram para os meses em que nem uma nem outra existe ainda.
    total +=
        faturas[cartao] ?? contasDeFatura[cartao] ?? parcelas[cartao] ?? 0.0;
  }
  return total;
}

/// Receitas que o usuario ja tem lancadas no mes, recebidas ou nao.
///
/// Nao filtra por `pago` porque a pergunta da tela e o que o mes movimenta, e
/// nao o que ja caiu na conta -- a receita de renda fixa, inclusive, nasce
/// sempre em aberto.
Future<double> _receitasLancadas(
  DatabaseExecutor db,
  int inicio,
  int fim,
) async {
  return _somar(
    db,
    'SELECT SUM(valor) AS total FROM lancamentos '
    'WHERE tipo_movimento = ? AND data_hora >= ? AND data_hora < ?',
    [TipoMovimento.receita.index, inicio, fim],
  );
}

/// Saidas ja vencidas e ainda em aberto, antes do horizonte.
Future<double> _vencidoAntesDe(DatabaseExecutor db, int inicio) async {
  final contas = await _somar(
    db,
    'SELECT SUM(valor) AS total FROM conta_pagar '
    'WHERE pago = 0 AND data_vencimento < ? '
    'AND (grupo_parcelas IS NULL OR grupo_parcelas NOT LIKE ?)',
    [inicio, '${kGrupoFaturaCartao}_%'],
  );
  final faturas = await _somar(
    db,
    'SELECT SUM(valor_total) AS total FROM fatura_cartao '
    'WHERE pago = 0 AND data_vencimento < ?',
    [inicio],
  );
  return contas + faturas;
}

/// Soma do cadastro das despesas fixas cujo mes ainda nao foi gerado.
double _fixasNaoGeradas(
  List<Map<String, Object?>> fixas,
  Set<String> jaGeradas,
  String anoMes,
) {
  var total = 0.0;
  for (final fixa in fixas) {
    final id = fixa['id'] as int?;
    if (id == null) continue;
    if (jaGeradas.contains('${kGrupoDespesaFixa}_${id}_$anoMes')) continue;
    total += (fixa['valor'] as num?)?.toDouble() ?? 0;
  }
  return total;
}

/// Soma do cadastro das fontes fixas cujo mes ainda nao foi gerado.
double _rendasNaoGeradas(
  List<Map<String, Object?>> fontes,
  Set<String> jaGeradas,
  String anoMes,
) {
  var total = 0.0;
  for (final fonte in fontes) {
    final id = fonte['id'] as int?;
    if (id == null) continue;
    if (jaGeradas.contains('${kGrupoRendaFixa}_${id}_$anoMes')) continue;
    total += (fonte['valor_base'] as num?)?.toDouble() ?? 0;
  }
  return total;
}

Future<Set<String>> _gruposExistentes(
  DatabaseExecutor db,
  String sql,
  List<Object?> args,
) async {
  final linhas = await db.rawQuery(sql, args);
  return {
    for (final l in linhas)
      if (l['grupo_parcelas'] != null) l['grupo_parcelas'] as String,
  };
}

Future<double> _somar(
  DatabaseExecutor db,
  String sql,
  List<Object?> args,
) async {
  final linhas = await db.rawQuery(sql, args);
  if (linhas.isEmpty) return 0;
  return (linhas.first['total'] as num?)?.toDouble() ?? 0;
}

/// Cartao sem id vira chave 0 para nao desaparecer da soma.
Future<Map<int, double>> _porCartao(
  DatabaseExecutor db,
  String sql,
  List<Object?> args,
) async {
  final linhas = await db.rawQuery(sql, args);
  final mapa = <int, double>{};
  for (final l in linhas) {
    final id = (l['id_cartao'] as num?)?.toInt() ?? 0;
    final total = (l['total'] as num?)?.toDouble() ?? 0;
    mapa[id] = (mapa[id] ?? 0) + total;
  }
  return mapa;
}

String _anoMes(DateTime mes) =>
    '${mes.year.toString().padLeft(4, '0')}'
    '${mes.month.toString().padLeft(2, '0')}';
