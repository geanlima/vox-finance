import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/sync/sync_registry.dart';

/// V64: a fila de entrada do sync.
///
/// Guarda as linhas que baixaram do servidor mas **ainda nao puderam ser
/// aplicadas**, porque a linha pai que elas referenciam nao existe neste
/// aparelho.
///
/// Por que isso acontece, se o servidor entrega em ordem causal: acontece em
/// conflito real. Alguem apaga a conta bancaria no celular enquanto o outro
/// aparelho lanca uma despesa naquela conta. As duas coisas sobem, e o pull
/// traz uma linha filha cujo pai foi apagado.
///
/// Por que uma tabela, e nao uma lista em memoria: a alternativa seria anular
/// a FK para a linha "caber", e FK nula em dado financeiro significa
/// lancamento sem conta -- numero que nao aparece em relatorio nenhum e que
/// ninguem vai perceber que falta. A outra alternativa, travar o cursor ate o
/// pai chegar, pararia o sync inteiro por causa de uma linha. Guardando em
/// disco, o cursor avanca e a linha fica esperando; como o cursor avancou, a
/// fila passa a ser a unica copia daquela linha, e por isso ela precisa
/// sobreviver a fechar o app.
///
/// E idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV64FilaEntrada {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 64;

  static Future<void> aplicar(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $kSyncFilaEntradaTable (
        tabela      TEXT    NOT NULL,
        sync_id     TEXT    NOT NULL,
        versao      INTEGER NOT NULL,
        excluido    INTEGER NOT NULL DEFAULT 0,
        dados       TEXT    NOT NULL,
        falta       TEXT,
        tentativas  INTEGER NOT NULL DEFAULT 0,
        recebido_em INTEGER NOT NULL,
        PRIMARY KEY (tabela, sync_id)
      );
    ''');

    // A fila e drenada em ordem de versao: entre duas versoes da mesma linha,
    // a mais nova e a que vale.
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_${kSyncFilaEntradaTable}_versao
      ON $kSyncFilaEntradaTable (versao);
    ''');
  }
}
