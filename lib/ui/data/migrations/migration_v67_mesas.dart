import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/data/migrations/migration_v63_sync.dart';

/// V67: a conta do bar passa a existir antes de virar lançamento.
///
/// Até a v66 o fluxo era: escolher os itens do cardápio e, na mesma hora,
/// salvar um lançamento. Isso só serve para quem já terminou de consumir e
/// sabe o total — e não é o que acontece numa mesa de barraca: pede-se uma
/// coisa, depois outra, e o valor só fecha no fim.
///
/// A **mesa** é essa conta aberta. Ela acumula [consumo_itens] enquanto o
/// consumo acontece, guarda por quantas pessoas a conta vai ser dividida e,
/// quando fecha, gera **um** lançamento com o que saiu do bolso do usuário —
/// que não é o total da mesa quando há gente para dividir.
///
/// Por que `pessoas` e `taxa_servico` ficam na mesa, e não só na hora de
/// fechar: os dois mudam o total que o usuário olha durante o consumo. Saber
/// "já deu R$ 46 por cabeça" no meio da noite é o ponto do recurso; calcular
/// isso só no fim chegaria tarde.
///
/// É idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV67Mesas {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 67;

  static Future<void> aplicar(Database db) async {
    await _criarMesas(db);
    await _ligarConsumoItens(db);

    // Mesma razão da v65 e da v66: a V63 não roda de novo pelo caminho normal
    // do upgrade, e sem ela `mesas` nasceria sem `sync_id` e sem gatilhos,
    // invisível para o motor de sync. A V63 é idempotente.
    await MigrationV63Sync.aplicar(db);
  }

  static Future<void> _criarMesas(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mesas (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nome TEXT NOT NULL,
        id_estabelecimento INTEGER,
        pessoas INTEGER NOT NULL DEFAULT 1,
        taxa_servico REAL NOT NULL DEFAULT 0,
        aberta INTEGER NOT NULL DEFAULT 1,
        id_lancamento INTEGER,
        valor_pago REAL,
        criado_em INTEGER NOT NULL,
        atualizado_em INTEGER NOT NULL,
        fechado_em INTEGER,
        FOREIGN KEY (id_estabelecimento) REFERENCES estabelecimentos (id) ON DELETE SET NULL,
        FOREIGN KEY (id_lancamento) REFERENCES lancamentos (id) ON DELETE SET NULL
      );
    ''');

    // A tela abre sempre pelas mesas abertas, e elas são poucas entre muitas
    // fechadas: o índice é o que evita varrer o histórico inteiro a cada vez.
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_mesas_aberta
      ON mesas (aberta, criado_em);
    ''');
  }

  /// Liga os itens consumidos à mesa, sem desligá-los do lançamento.
  ///
  /// As duas chaves convivem de propósito: `id_mesa` é onde o item nasce e
  /// vive enquanto a conta está aberta; `id_lancamento` é preenchido quando a
  /// mesa fecha, e é o que faz o extrato de um lançamento antigo continuar
  /// abrindo — inclusive das contas lançadas antes desta versão existir.
  static Future<void> _ligarConsumoItens(Database db) async {
    await _addColunaSegura(db, 'consumo_itens', 'id_mesa', 'INTEGER');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_consumo_itens_mesa
      ON consumo_itens (id_mesa);
    ''');
  }

  static Future<bool> _temColuna(
    Database db,
    String tabela,
    String coluna,
  ) async {
    final info = await db.rawQuery('PRAGMA table_info($tabela);');
    return info.any(
      (c) => (c['name'] as String).toLowerCase() == coluna.toLowerCase(),
    );
  }

  static Future<void> _addColunaSegura(
    Database db,
    String tabela,
    String coluna,
    String definicao,
  ) async {
    if (await _temColuna(db, tabela, coluna)) return;
    await db.execute('ALTER TABLE $tabela ADD COLUMN $coluna $definicao;');
  }
}
