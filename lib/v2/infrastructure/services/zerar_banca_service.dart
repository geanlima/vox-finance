import 'package:sqflite/sqflite.dart';

/// Resultado da operação de zerar banca
class ZerarBancaResult {
  /// Número de movimentos deletados (anteriores à data de corte)
  final int movimentosDeletados;

  /// Número de parcelamentos mantidos (mês de referência >= mês de corte)
  final int parcelamentosMantidos;

  /// Número de parcelamentos removidos (mês de referência anterior ao corte)
  final int parcelamentosRemovidos;

  /// Número de despesas fixas removidas
  final int despesasFixasRemovidas;

  /// Número de despesas variáveis removidas
  final int despesasVariaveisRemovidas;

  /// Número de ganhos removidos
  final int ganhosRemovidos;

  /// Data em que a banca foi zerada (ISO format: yyyy-MM-dd)
  final String dataZerada;

  /// Mensagem descritiva da operação
  final String mensagem;

  const ZerarBancaResult({
    required this.movimentosDeletados,
    required this.parcelamentosMantidos,
    required this.parcelamentosRemovidos,
    required this.despesasFixasRemovidas,
    required this.despesasVariaveisRemovidas,
    required this.ganhosRemovidos,
    required this.dataZerada,
    required this.mensagem,
  });

  /// Total de registros apagados em todas as tabelas
  int get totalRemovido =>
      movimentosDeletados +
      parcelamentosRemovidos +
      despesasFixasRemovidas +
      despesasVariaveisRemovidas +
      ganhosRemovidos;
}

/// Serviço para zerar o histórico financeiro mantendo os débitos vigentes.
///
/// A operação apaga o histórico anterior à data de corte, de modo que o saldo
/// acumulado até essa data passe a ser zero. Movimentos lançados a partir da
/// data de corte continuam valendo.
class ZerarBancaService {
  final Database db;

  const ZerarBancaService(this.db);

  static final RegExp _formatoIso = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Zera o histórico financeiro a partir da data especificada.
  ///
  /// Remove:
  /// - Movimentos (entradas e saídas) com data anterior a [dataInicio]
  /// - Parcelamentos, despesas fixas e despesas variáveis cujo mês de
  ///   referência é anterior ao mês de [dataInicio], pagos ou não
  /// - Ganhos com data anterior a [dataInicio]
  ///
  /// Mantém, intactos e com o status original:
  /// - Movimentos a partir de [dataInicio]
  /// - Parcelamentos, despesas e ganhos do mês de [dataInicio] em diante
  ///   (inclusive as parcelas futuras de um parcelamento em andamento)
  ///
  /// [dataInicio] é uma string ISO `yyyy-MM-dd`; se omitida, usa a data atual.
  /// Lança [ArgumentError] se a data for mal formatada ou inexistente.
  Future<ZerarBancaResult> zerarBanca({
    String? dataInicio,
  }) async {
    final dataZerada = dataInicio ?? _today();
    _validarData(dataZerada);

    // Mês de referência como número único (ano * 12 + mês): evita comparações
    // aninhadas de ano/mês e o risco de precedência entre AND e OR.
    final corteRef = _referenciaMensal(dataZerada);

    int movimentosDeletados = 0;
    int parcelamentosMantidos = 0;
    int parcelamentosRemovidos = 0;
    int despesasFixasRemovidas = 0;
    int despesasVariaveisRemovidas = 0;
    int ganhosRemovidos = 0;

    await db.transaction((txn) async {
      // ============================================================
      // 1. Movimentos anteriores à data de corte
      // ============================================================
      movimentosDeletados = await txn.rawDelete(
        'DELETE FROM movimentos WHERE data < ?',
        [dataZerada],
      );

      // ============================================================
      // 2. Parcelamentos
      // Os anteriores ao mês de corte são apagados; os do mês de corte
      // em diante permanecem como estão (incluindo parcelas futuras).
      // ============================================================
      parcelamentosMantidos = Sqflite.firstIntValue(
            await txn.rawQuery(
              '''
              SELECT COUNT(*) FROM parcelamentos
              WHERE (ano_ref * 12 + mes_ref) >= ?
              ''',
              [corteRef],
            ),
          ) ??
          0;

      parcelamentosRemovidos = await txn.rawDelete(
        'DELETE FROM parcelamentos WHERE (ano_ref * 12 + mes_ref) < ?',
        [corteRef],
      );

      // ============================================================
      // 3. Despesas fixas anteriores ao mês de corte
      // ============================================================
      despesasFixasRemovidas = await txn.rawDelete(
        'DELETE FROM despesas_fixas WHERE (ano_ref * 12 + mes_ref) < ?',
        [corteRef],
      );

      // ============================================================
      // 4. Despesas variáveis anteriores ao mês de corte
      // ============================================================
      despesasVariaveisRemovidas = await txn.rawDelete(
        'DELETE FROM despesas_variaveis WHERE (ano_ref * 12 + mes_ref) < ?',
        [corteRef],
      );

      // ============================================================
      // 5. Ganhos anteriores à data de corte
      // ============================================================
      ganhosRemovidos = await txn.rawDelete(
        'DELETE FROM ganhos WHERE data_iso < ?',
        [dataZerada],
      );
    });

    final mensagem = '''
Banca zerada com sucesso em $dataZerada!
- Movimentos removidos: $movimentosDeletados
- Parcelamentos mantidos: $parcelamentosMantidos
- Parcelamentos removidos: $parcelamentosRemovidos
- Despesas fixas removidas: $despesasFixasRemovidas
- Despesas variáveis removidas: $despesasVariaveisRemovidas
- Ganhos removidos: $ganhosRemovidos'''
        .trim();

    return ZerarBancaResult(
      movimentosDeletados: movimentosDeletados,
      parcelamentosMantidos: parcelamentosMantidos,
      parcelamentosRemovidos: parcelamentosRemovidos,
      despesasFixasRemovidas: despesasFixasRemovidas,
      despesasVariaveisRemovidas: despesasVariaveisRemovidas,
      ganhosRemovidos: ganhosRemovidos,
      dataZerada: dataZerada,
      mensagem: mensagem,
    );
  }

  /// Valida que [data] é uma data real no formato ISO `yyyy-MM-dd`.
  void _validarData(String data) {
    if (!_formatoIso.hasMatch(data)) {
      throw ArgumentError.value(
        data,
        'dataInicio',
        'A data deve estar no formato yyyy-MM-dd',
      );
    }

    // DateTime.parse normaliza datas inexistentes (2024-02-31 -> 2024-03-02),
    // então comparamos o valor normalizado com o original.
    final parsed = DateTime.tryParse(data);
    if (parsed == null || _iso(parsed) != data) {
      throw ArgumentError.value(
        data,
        'dataInicio',
        'Data inexistente no calendário',
      );
    }
  }

  /// Converte `yyyy-MM-dd` em um número de mês contínuo (ano * 12 + mês)
  int _referenciaMensal(String data) {
    final ano = int.parse(data.substring(0, 4));
    final mes = int.parse(data.substring(5, 7));
    return ano * 12 + mes;
  }

  /// Retorna a data de hoje em formato ISO (yyyy-MM-dd)
  String _today() => _iso(DateTime.now());

  String _iso(DateTime data) => data.toIso8601String().split('T')[0];
}
