import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/data/migrations/migration_v63_sync.dart';

/// V68: a conta do mes guarda quanto era esperado, alem de quanto saiu.
///
/// Ate a v67 a conta tinha um unico campo de dinheiro. Ao pagar com valor
/// diferente do cadastrado, esse campo era sobrescrito e o valor esperado
/// desaparecia — nao dava para dizer, depois, que a luz veio R$ 12 mais cara.
///
/// Guardar o esperado **na conta do mes**, e nao so no cadastro da despesa
/// fixa, e o ponto da migration: o cadastro muda com o tempo (aluguel reajusta)
/// e, se a comparacao usasse o valor atual do cadastro, os meses antigos
/// passariam a mostrar uma diferenca que nunca existiu.
///
/// `valor` continua sendo o valor que vale para todos os totais do app: antes
/// de pagar e o previsto, depois de pagar e o que saiu. Nada mais precisou
/// mudar por causa desta coluna.
///
/// E idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV68ValorPrevisto {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 68;

  static Future<void> aplicar(Database db) async {
    await _adicionarColuna(db);
    await _preencherHistorico(db);

    // Mesma razao das v65 a v67: a V63 nao roda de novo pelo caminho normal
    // do upgrade, entao quem cria coluna nova chama a sincronizacao aqui.
    await MigrationV63Sync.aplicar(db);
  }

  static Future<void> _adicionarColuna(Database db) async {
    final colunas = await db.rawQuery('PRAGMA table_info(conta_pagar)');
    final existe = colunas.any((c) => c['name'] == 'valor_previsto');
    if (existe) return;

    await db.execute('ALTER TABLE conta_pagar ADD COLUMN valor_previsto REAL');
  }

  /// As contas que ja existem recebem o valor atual como previsto.
  ///
  /// Sem isto, todo mes anterior a esta versao apareceria com diferenca nula
  /// mas campo vazio, e a tela teria de tratar dois casos de "nao sei". Como
  /// ate aqui o valor pago sempre sobrescrevia o previsto, igualar os dois e
  /// a unica leitura honesta do passado: nao da para saber a diferenca de um
  /// mes em que ela nao foi guardada.
  static Future<void> _preencherHistorico(Database db) async {
    await db.execute(
      'UPDATE conta_pagar SET valor_previsto = valor '
      'WHERE valor_previsto IS NULL',
    );
  }
}
