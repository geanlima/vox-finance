import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/data/migrations/migration_v63_sync.dart';

/// V65: a base de produtos lida de cardápio e os itens de cada conta.
///
/// Duas tabelas, com papéis diferentes de propósito:
///
/// - **`produtos`** é o catálogo: o que o cardápio oferece e por quanto. Vive
///   mais que uma conta — a foto é tirada uma vez e o produto serve para todo
///   lançamento futuro naquele lugar.
/// - **`consumo_itens`** é o extrato de uma conta: o que foi consumido,
///   quantas unidades e a que preço, ligado ao lançamento que pagou.
///
/// É idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV65Produtos {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 65;

  static Future<void> aplicar(Database db) async {
    await _criarProdutos(db);
    await _criarConsumoItens(db);

    // A V63 é quem põe as colunas de sync, os índices e os gatilhos em cada
    // tabela de `kSyncTables`. Num aparelho que já está na v64 ela não roda
    // de novo pelo caminho normal do upgrade, e as duas tabelas acima
    // nasceriam sem `sync_id` — ou seja, invisíveis para o motor de sync.
    // Chamar aqui resolve: a V63 é idempotente e só mexe no que falta.
    await MigrationV63Sync.aplicar(db);
  }

  /// O catálogo lido do cardápio.
  static Future<void> _criarProdutos(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS produtos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nome TEXT NOT NULL,
        preco REAL NOT NULL DEFAULT 0,
        estabelecimento TEXT,
        criado_em INTEGER NOT NULL,
        atualizado_em INTEGER NOT NULL
      );
    ''');

    // A tela de produtos busca por nome a cada tecla digitada.
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_produtos_nome
      ON produtos (nome);
    ''');

    // Agrupar por lugar é a visão natural da lista: o cardápio do bar da
    // esquina não se mistura com o da pizzaria.
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_produtos_estabelecimento
      ON produtos (estabelecimento);
    ''');
  }

  /// O que foi consumido em cada conta.
  ///
  /// `nome` e `preco_unitario` são cópia do produto no momento do lançamento,
  /// não uma leitura de `produtos` na hora de exibir. Preço de cardápio muda,
  /// e a conta de março tem de continuar mostrando o que se pagou em março.
  /// Por isso também `id_produto` pode ser nulo: o produto apagado do
  /// catálogo não apaga o histórico da conta.
  static Future<void> _criarConsumoItens(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS consumo_itens (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        id_lancamento INTEGER,
        id_produto INTEGER,
        nome TEXT NOT NULL,
        preco_unitario REAL NOT NULL DEFAULT 0,
        quantidade REAL NOT NULL DEFAULT 1,
        criado_em INTEGER NOT NULL,
        FOREIGN KEY (id_lancamento) REFERENCES lancamentos (id) ON DELETE CASCADE,
        FOREIGN KEY (id_produto) REFERENCES produtos (id) ON DELETE SET NULL
      );
    ''');

    // Abrir o detalhe de uma conta é sempre "os itens deste lançamento".
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_consumo_itens_lancamento
      ON consumo_itens (id_lancamento);
    ''');
  }
}
