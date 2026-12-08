import 'package:sqflite/sqflite.dart';

/// O que a limpeza apagou, para a tela poder prestar contas.
class ResultadoLimpeza {
  final int lancamentosRemovidos;
  final int contasRemovidas;
  final int contasMantidas;
  final int faturasRemovidas;
  final int mesasRemovidas;
  final DateTime corte;

  const ResultadoLimpeza({
    required this.lancamentosRemovidos,
    required this.contasRemovidas,
    required this.contasMantidas,
    required this.faturasRemovidas,
    required this.mesasRemovidas,
    required this.corte,
  });

  int get totalRemovido =>
      lancamentosRemovidos +
      contasRemovidas +
      faturasRemovidas +
      mesasRemovidas;

  bool get nadaParaApagar => totalRemovido == 0;
}

/// Apaga o historico financeiro anterior a [corte] no banco do aplicativo.
///
/// Recebe o banco por parametro em vez de abri-lo por conta propria por dois
/// motivos: a tela precisa rodar tudo numa transacao, para nao deixar o banco
/// pela metade se algo falhar no meio, e assim a regra fica testavel sem
/// aparelho.
///
/// **Debitos vigentes.** Com [manterDebitosVigentes] ligado, nada que ainda
/// esta em aberto e apagado, mesmo sendo antigo: uma parcela de dezembro que
/// vence em marco continua sendo uma divida real, e some-la do historico faria
/// o usuario esquecer de pagar. Desligado, o corte e por data e ponto.
///
/// **Vinculos.** O projeto nunca liga `PRAGMA foreign_keys`, entao apagar
/// lancamento nao limpa sozinho quem apontava para ele. As referencias de
/// quem sobrevive sao soltas a mao antes da exclusao; sem isso, uma conta
/// mantida ficaria apontando para um lancamento que nao existe mais.
Future<ResultadoLimpeza> limparHistoricoAnteriorA(
  DatabaseExecutor db, {
  required DateTime corte,
  bool manterDebitosVigentes = true,
}) async {
  final diaCorte = DateTime(corte.year, corte.month, corte.day);
  final ms = diaCorte.millisecondsSinceEpoch;

  // Em aberto so conta como "vigente" quando o usuario pediu para manter.
  final soQuitados = manterDebitosVigentes ? ' AND pago = 1' : '';

  final idsContas = await _ids(
    db,
    'SELECT id FROM conta_pagar WHERE data_vencimento < ?$soQuitados',
    [ms],
  );
  final contasMantidas =
      manterDebitosVigentes
          ? await _contar(
            db,
            'SELECT COUNT(*) FROM conta_pagar '
            'WHERE data_vencimento < ? AND pago = 0',
            [ms],
          )
          : 0;

  final idsFaturas = await _ids(
    db,
    'SELECT id FROM fatura_cartao WHERE data_vencimento < ?$soQuitados',
    [ms],
  );

  // Mesa so entra no corte depois de fechada: uma mesa aberta e consumo de
  // agora, por mais antiga que seja a data em que foi aberta.
  final idsMesas = await _ids(
    db,
    'SELECT id FROM mesas WHERE aberta = 0 AND fechado_em IS NOT NULL '
    'AND fechado_em < ?',
    [ms],
  );

  final idsLancamentos = await _ids(
    db,
    'SELECT id FROM lancamentos WHERE data_hora < ?$soQuitados',
    [ms],
  );

  if (idsLancamentos.isEmpty &&
      idsContas.isEmpty &&
      idsFaturas.isEmpty &&
      idsMesas.isEmpty) {
    return ResultadoLimpeza(
      lancamentosRemovidos: 0,
      contasRemovidas: 0,
      contasMantidas: contasMantidas,
      faturasRemovidas: 0,
      mesasRemovidas: 0,
      corte: diaCorte,
    );
  }

  // Quem fica nao pode ficar apontando para o que saiu.
  if (idsLancamentos.isNotEmpty) {
    final lista = idsLancamentos.join(',');
    await db.execute(
      'UPDATE conta_pagar SET id_lancamento = NULL '
      'WHERE id_lancamento IN ($lista)',
    );
    await db.execute(
      'UPDATE mesas SET id_lancamento = NULL WHERE id_lancamento IN ($lista)',
    );
    await db.execute(
      'DELETE FROM fatura_cartao_lancamento WHERE id_lancamento IN ($lista)',
    );
  }

  // Filhos primeiro, pelo mesmo motivo: sem FK ligada ninguem os apaga sozinho.
  if (idsFaturas.isNotEmpty) {
    await db.execute(
      'DELETE FROM fatura_cartao_lancamento '
      'WHERE id_fatura IN (${idsFaturas.join(',')})',
    );
  }
  if (idsMesas.isNotEmpty) {
    await db.execute(
      'DELETE FROM consumo_itens WHERE id_mesa IN (${idsMesas.join(',')})',
    );
  }

  final mesas = await _apagar(db, 'mesas', idsMesas);
  final faturas = await _apagar(db, 'fatura_cartao', idsFaturas);
  final contas = await _apagar(db, 'conta_pagar', idsContas);
  final lancamentos = await _apagar(db, 'lancamentos', idsLancamentos);

  return ResultadoLimpeza(
    lancamentosRemovidos: lancamentos,
    contasRemovidas: contas,
    contasMantidas: contasMantidas,
    faturasRemovidas: faturas,
    mesasRemovidas: mesas,
    corte: diaCorte,
  );
}

Future<List<int>> _ids(
  DatabaseExecutor db,
  String sql,
  List<Object?> args,
) async {
  final linhas = await db.rawQuery(sql, args);
  return [
    for (final l in linhas)
      if (l['id'] != null) l['id'] as int,
  ];
}

Future<int> _contar(DatabaseExecutor db, String sql, List<Object?> args) async {
  final linhas = await db.rawQuery(sql, args);
  return Sqflite.firstIntValue(linhas) ?? 0;
}

/// Apaga por id, e nao repetindo o filtro de data da consulta.
///
/// Os ids ja foram decididos acima; refazer o `WHERE` aqui abriria espaco para
/// as duas condicoes divergirem e a contagem devolvida nao corresponder ao que
/// saiu do banco.
Future<int> _apagar(DatabaseExecutor db, String tabela, List<int> ids) async {
  if (ids.isEmpty) return 0;
  return db.rawDelete('DELETE FROM $tabela WHERE id IN (${ids.join(',')})');
}
