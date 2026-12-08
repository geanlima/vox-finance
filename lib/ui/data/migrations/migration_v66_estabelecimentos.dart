import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/data/migrations/migration_v63_sync.dart';

/// V66: o local vira cadastro, em vez de texto digitado a cada cardápio.
///
/// A v65 guardava o lugar como `produtos.estabelecimento TEXT`. Na prática
/// isso não dava para usar: não havia como cadastrar um lugar **antes** de ter
/// produto nele, e "Barraca Mar e Sol" digitado com um acento a menos na
/// segunda foto virava um segundo lugar, com o catálogo partido em dois.
///
/// Com tabela própria, o usuário escolhe o lugar de uma lista e importa o
/// cardápio dentro dele.
///
/// Sobre o nome: na UI isto se chama **Local**, que é como o usuário fala. No
/// banco é `estabelecimentos` porque "local" já tem outro sentido no projeto
/// — no sync, `colunasLocais` é o que **não** sai do aparelho — e duas coisas
/// com o mesmo nome em camadas vizinhas custa caro depois.
///
/// É idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV66Estabelecimentos {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 66;

  static Future<void> aplicar(Database db) async {
    await _criarEstabelecimentos(db);
    await _ligarProdutos(db);
    await _migrarTextoParaCadastro(db);

    // Mesma razão da v65: a V63 não roda de novo pelo caminho normal do
    // upgrade, e sem ela a tabela nova nasceria sem `sync_id` e sem gatilhos,
    // invisível para o motor de sync. A V63 é idempotente.
    await MigrationV63Sync.aplicar(db);
  }

  static Future<void> _criarEstabelecimentos(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS estabelecimentos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nome TEXT NOT NULL,
        observacao TEXT,
        criado_em INTEGER NOT NULL,
        atualizado_em INTEGER NOT NULL
      );
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_estabelecimentos_nome
      ON estabelecimentos (nome);
    ''');
  }

  static Future<void> _ligarProdutos(Database db) async {
    await _addColunaSegura(db, 'produtos', 'id_estabelecimento', 'INTEGER');

    // A lista de produtos é sempre "o cardápio deste lugar".
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_produtos_estabelecimento_id
      ON produtos (id_estabelecimento);
    ''');
  }

  /// Transforma os textos já digitados na v65 em cadastros de verdade.
  ///
  /// Roda com os gatilhos de sync desligados? Não: aqui é desejável que as
  /// linhas fiquem pendentes, porque o cadastro novo precisa subir. O que não
  /// pode é perder o vínculo — por isso o produto é atualizado na mesma
  /// passada em que o lugar é criado.
  static Future<void> _migrarTextoParaCadastro(Database db) async {
    if (!await _temColuna(db, 'produtos', 'estabelecimento')) return;

    final nomes = await db.rawQuery('''
      SELECT DISTINCT TRIM(estabelecimento) AS nome
      FROM produtos
      WHERE estabelecimento IS NOT NULL
        AND TRIM(estabelecimento) <> ''
        AND id_estabelecimento IS NULL
    ''');

    final agora = DateTime.now().millisecondsSinceEpoch;

    for (final linha in nomes) {
      final nome = linha['nome'] as String;

      final existentes = await db.query(
        'estabelecimentos',
        columns: ['id'],
        where: 'nome = ? COLLATE NOCASE',
        whereArgs: [nome],
        limit: 1,
      );

      final id = existentes.isNotEmpty
          ? existentes.first['id'] as int
          : await db.insert('estabelecimentos', {
              'nome': nome,
              'criado_em': agora,
              'atualizado_em': agora,
            });

      await db.rawUpdate(
        '''
        UPDATE produtos SET id_estabelecimento = ?
        WHERE id_estabelecimento IS NULL
          AND TRIM(estabelecimento) = ? COLLATE NOCASE
        ''',
        [id, nome],
      );
    }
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
