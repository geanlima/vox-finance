import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/data/migrations/migration_v63_sync.dart';

/// V69: a conta bancaria passa a ter saldo.
///
/// A tela de contas sempre prometeu, no proprio texto, cadastrar as contas
/// para "acompanhar o saldo de cada uma" -- e saldo nao existia em lugar
/// nenhum do aplicativo. O usuario respondia a pergunta mais basica de um
/// controle financeiro, "quanto eu tenho", olhando o extrato do banco.
///
/// So o **saldo inicial** e guardado. O saldo de hoje e calculado a partir
/// dele mais os lancamentos ja liquidados da conta, e nao gravado numa coluna:
/// um numero mantido a mao sai do lugar no primeiro lancamento editado ou
/// apagado, e a partir dai mente em silencio.
///
/// E idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV69SaldoConta {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 69;

  static Future<void> aplicar(Database db) async {
    await _adicionarColuna(db);

    // Mesma razao das v65 a v68: a V63 nao roda de novo pelo caminho normal
    // do upgrade, entao quem cria coluna nova chama a sincronizacao aqui.
    await MigrationV63Sync.aplicar(db);
  }

  static Future<void> _adicionarColuna(Database db) async {
    final colunas = await db.rawQuery('PRAGMA table_info(conta_bancaria)');
    if (colunas.any((c) => c['name'] == 'saldo_inicial')) return;

    // Zero como padrao, e nao nulo: conta sem saldo informado comeca do zero,
    // que e o que o usuario ve antes de abrir o cadastro para dizer quanto
    // tinha no dia em que comecou a usar o aplicativo.
    await db.execute(
      'ALTER TABLE conta_bancaria '
      'ADD COLUMN saldo_inicial REAL NOT NULL DEFAULT 0',
    );
  }
}
