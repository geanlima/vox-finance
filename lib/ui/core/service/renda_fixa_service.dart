import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/core/enum/categoria.dart';
import 'package:vox_finance/ui/core/enum/forma_pagamento.dart';
import 'package:vox_finance/ui/core/service/app_parametros_service.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';
import 'package:vox_finance/ui/data/service/db_service.dart';

/// Prefixo do grupo que identifica a receita gerada por uma fonte de renda.
///
/// Mesma ideia do `FIXA_` das despesas: e por ele que a geracao sabe que o mes
/// ja foi criado e nao duplica a cada vez que a Home abre.
const String kGrupoRendaFixa = 'RENDA';

/// Gera, para [referencia], a receita prevista de cada fonte de renda fixa.
///
/// Existe para corrigir uma assimetria que fazia o mes nascer torto: a despesa
/// fixa se lancava sozinha na virada do mes e a renda fixa nao, entao quem nao
/// digitasse o salario a mao via todo mes no vermelho.
///
/// A receita nasce **prevista**, nao recebida (`pago = 0`). Os totais do mes
/// nao filtram por `pago`, entao ela ja aparece no quanto entrou -- que e o
/// ponto -- sem que o aplicativo afirme que o dinheiro caiu na conta. Quando
/// cair, o usuario marca.
///
/// Devolve quantas receitas foram criadas. E idempotente: rodar de novo no
/// mesmo mes nao duplica nada.
Future<int> gerarReceitasFixasDoMes(
  DatabaseExecutor db,
  DateTime referencia, {
  DateTime? dataInicioUso,
}) async {
  final mes = DateTime(referencia.year, referencia.month, 1);

  if (dataInicioUso != null &&
      AppParametrosService.mesReferenciaInteiroAntesDaDataInicio(
        mes,
        dataInicioUso,
      )) {
    return 0;
  }

  final anoMes =
      '${mes.year.toString().padLeft(4, '0')}'
      '${mes.month.toString().padLeft(2, '0')}';

  final fontes = await db.query(
    'fontes_renda',
    where: 'ativa = 1 AND fixa = 1 AND valor_base > 0',
  );

  final ultimoDia = DateTime(mes.year, mes.month + 1, 0).day;
  var criadas = 0;

  for (final fonte in fontes) {
    final id = fonte['id'] as int?;
    if (id == null) continue;

    final grupo = '${kGrupoRendaFixa}_${id}_$anoMes';
    final valor = (fonte['valor_base'] as num?)?.toDouble() ?? 0;

    // Dia 1 quando a fonte nao diz qual e: melhor a receita aparecer no
    // comeco do mes do que nao aparecer.
    final diaPrevisto = (fonte['dia_previsto'] as int?) ?? 1;
    final dia = diaPrevisto.clamp(1, ultimoDia);
    final quando = DateTime(mes.year, mes.month, dia, 12);

    if (dataInicioUso != null &&
        AppParametrosService.deveIgnorarVencimento(quando, dataInicioUso)) {
      continue;
    }

    final existente = await db.query(
      'lancamentos',
      columns: ['id', 'pago'],
      where: 'grupo_parcelas = ?',
      whereArgs: [grupo],
      limit: 1,
    );

    if (existente.isNotEmpty) {
      // Enquanto nao foi recebida, a previsao acompanha o cadastro: um
      // aumento de salario deve valer para o mes que ainda vai cair. Depois
      // de recebida nao se mexe, senao o valor real seria reescrito.
      if ((existente.first['pago'] as int? ?? 0) == 0) {
        await db.update(
          'lancamentos',
          {
            'valor': valor,
            'descricao': (fonte['nome'] as String?) ?? 'Renda',
            'data_hora': quando.millisecondsSinceEpoch,
          },
          where: 'grupo_parcelas = ?',
          whereArgs: [grupo],
        );
      }
      continue;
    }

    final lancamento = Lancamento(
      valor: valor,
      descricao: (fonte['nome'] as String?) ?? 'Renda',
      // Transferencia e como salario e aluguel chegam. O cadastro de fonte de
      // renda nao pergunta a forma, entao esta e a suposicao menos errada --
      // e o usuario pode trocar abrindo o lancamento.
      formaPagamento: FormaPagamento.transferencia,
      dataHora: quando,
      pagamentoFatura: false,
      pago: false,
      categoria: Categoria.outros,
      tipoMovimento: TipoMovimento.receita,
      grupoParcelas: grupo,
    );

    final dados = lancamento.toMap()..remove('id');
    await db.insert(
      'lancamentos',
      dados,
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    criadas++;
  }

  return criadas;
}

/// Gatilho da geracao, chamado de onde a Home ja chamava o das despesas fixas.
class RendaFixaService {
  final DbService _dbService;

  RendaFixaService({DbService? dbService})
    : _dbService = dbService ?? DbService();

  Future<int> gerarNoMesAtualSeNecessario() async {
    final db = await _dbService.db;
    final inicio = await AppParametrosService.instance.getDataInicioUso();
    final hoje = DateTime.now();

    return gerarReceitasFixasDoMes(
      db,
      DateTime(hoje.year, hoje.month, 1),
      dataInicioUso: inicio,
    );
  }
}
