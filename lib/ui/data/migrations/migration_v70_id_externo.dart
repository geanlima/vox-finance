import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/data/migrations/migration_v63_sync.dart';

/// V70: o lancamento guarda o identificador que o banco deu a ele.
///
/// Ate aqui todo lancamento nascia digitado, e nao havia nada fora do app com
/// que compara-lo. Com a importacao de extrato passa a haver: o OFX traz um
/// `FITID` por movimento, unico e estavel no banco de origem.
///
/// **Por que uma coluna, e nao so a conciliacao por valor e data.** A
/// conciliacao por semelhanca e um palpite: ela existe para pegar o que o
/// usuario digitou a mao e nao tem identificador nenhum. Reimportar o mesmo
/// arquivo e outra coisa -- ali ha certeza, e certeza nao deve depender de
/// palpite. Sem esta coluna, importar o extrato de novo no mes seguinte
/// (quando o arquivo do banco cobre o periodo anterior tambem) duplicaria o
/// que ja entrou, e o usuario nao tem como descobrir qual das duas copias
/// apagar.
///
/// A coluna aceita nulo porque a esmagadora maioria dos lancamentos continua
/// sendo digitada, e nao tem identificador de banco algum.
///
/// E idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV70IdExterno {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 70;

  static Future<void> aplicar(Database db) async {
    await _adicionarColuna(db);
    await _criarIndice(db);

    // Mesma razao das v65 a v69: a V63 nao roda de novo pelo caminho normal
    // do upgrade, entao quem cria coluna nova chama a sincronizacao aqui.
    await MigrationV63Sync.aplicar(db);
  }

  static Future<void> _adicionarColuna(Database db) async {
    final colunas = await db.rawQuery('PRAGMA table_info(lancamentos)');
    final existe = colunas.any((c) => c['name'] == 'id_externo');
    if (existe) return;

    await db.execute('ALTER TABLE lancamentos ADD COLUMN id_externo TEXT');
  }

  /// O indice e parcial de proposito.
  ///
  /// Quase todo lancamento tem `id_externo` nulo, e indexar milhares de nulos
  /// so ocupa espaco. A unica consulta que usa esta coluna pergunta se um
  /// identificador **conhecido** ja existe, e e so isso que o indice precisa
  /// cobrir.
  ///
  /// Nao e UNIQUE: o mesmo arquivo pode ser importado em duas contas
  /// diferentes do usuario (conta e cartao do mesmo banco repetem FITID em
  /// alguns bancos), e um indice unico recusaria a segunda com erro de banco
  /// em vez de deixar a conciliacao decidir.
  static Future<void> _criarIndice(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_lancamentos_id_externo '
      'ON lancamentos(id_externo) WHERE id_externo IS NOT NULL',
    );
  }
}
