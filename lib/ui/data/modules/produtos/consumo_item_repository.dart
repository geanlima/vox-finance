import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/data/database/database_initializer.dart';
import 'package:vox_finance/ui/data/models/consumo_item.dart';

/// Os itens consumidos em cada conta.
class ConsumoItemRepository {
  Future<Database> get _db async => DatabaseInitializer.initialize();

  /// Grava os itens de uma conta já lançada.
  ///
  /// Substitui o que houver para aquele lançamento em vez de acrescentar:
  /// salvar duas vezes a mesma conta é erro de toque, não conta em dobro.
  Future<void> salvarDaConta(int idLancamento, List<ConsumoItem> itens) async {
    final db = await _db;

    await db.transaction((txn) async {
      await txn.delete(
        'consumo_itens',
        where: 'id_lancamento = ?',
        whereArgs: [idLancamento],
      );

      for (final item in itens) {
        final dados = item.toMap()
          ..remove('id')
          ..['id_lancamento'] = idLancamento;
        await txn.insert('consumo_itens', dados);
      }
    });

    Sync.agendar();
  }

  /// Os itens de uma conta, na ordem em que foram lançados.
  Future<List<ConsumoItem>> doLancamento(int idLancamento) async {
    final db = await _db;
    final rows = await db.query(
      'consumo_itens',
      where: 'id_lancamento = ?',
      whereArgs: [idLancamento],
      orderBy: 'id ASC',
    );

    return rows.map(ConsumoItem.fromMap).toList();
  }

  /// Os lançamentos que têm itens, do mais recente para o mais antigo.
  ///
  /// Devolve só os ids: quem monta a tela já tem o [LancamentoRepository]
  /// para buscar os lançamentos, e duplicar aqui a leitura de `lancamentos`
  /// (com fatura, cartão e parcela) seria repetir regra que já existe lá.
  Future<List<int>> lancamentosComItens({int limite = 50}) async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT ci.id_lancamento AS id
      FROM consumo_itens ci
      INNER JOIN lancamentos l ON l.id = ci.id_lancamento
      GROUP BY ci.id_lancamento
      ORDER BY MAX(l.data_hora) DESC
      LIMIT ?
    ''', [limite]);

    return rows.map((r) => r['id'] as int).toList();
  }

  /// Apaga itens cujo lançamento já não existe.
  ///
  /// Órfão aqui é item sem mesa **e** sem lançamento: enquanto a mesa está
  /// aberta o item não tem lançamento nenhum, e apagá-lo por isso esvaziaria
  /// a conta que o usuário está montando.
  ///
  /// O app apaga lançamento com `DELETE` em vários lugares, e o
  /// `ON DELETE CASCADE` da tabela não roda porque o projeto nunca liga
  /// `PRAGMA foreign_keys`. Sem esta limpeza os itens ficariam para sempre,
  /// pesando o sync com linha que não representa mais nada.
  Future<int> limparOrfaos() async {
    final db = await _db;
    final apagados = await db.rawDelete('''
      DELETE FROM consumo_itens
      WHERE (id_mesa IS NULL OR id_mesa NOT IN (SELECT id FROM mesas))
        AND (id_lancamento IS NULL
             OR id_lancamento NOT IN (SELECT id FROM lancamentos))
    ''');

    if (apagados > 0) Sync.agendar();
    return apagados;
  }
}
