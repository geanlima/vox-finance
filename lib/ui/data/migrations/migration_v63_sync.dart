import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/sync/sync_registry.dart';

/// V63: prepara o banco local para sincronizar com a API.
///
/// Nao liga sync nenhum e nao fala com a rede. So acrescenta, nas tabelas de
/// [kSyncTables], as colunas sem as quais nenhum motor de sync funciona:
///
/// - **identidade global** (`sync_id`): o `id` INTEGER AUTOINCREMENT atual e
///   local. Dois aparelhos criam `lancamentos.id = 1` para lancamentos
///   diferentes, entao ele nao pode viajar. O `id` continua existindo e
///   continua sendo a chave das 47 FKs locais -- nada quebra.
/// - **dono** (`sync_usuario_id`): hoje nao existe uma unica coluna de dono no
///   projeto. O banco assume uma pessoa por aparelho. Num banco central, sem
///   isso, os dados de todos caem na mesma pilha.
/// - **versao** (`sync_versao`): sem ela o sync nao distingue "mudou" de "nao
///   mudou".
/// - **lapide** (`sync_excluido`): sem ela a exclusao nao propaga, e uma linha
///   apagada offline volta no sync seguinte.
/// - **fila de saida** (`sync_pendente`): o que o servidor ainda nao confirmou.
///
/// Tudo e idempotente: pode rodar em banco novo, em banco antigo, e de novo.
class MigrationV63Sync {
  /// Versao do schema em que esta migration entrou.
  static const int versao = 63;

  /// Aplica as colunas, os indices e a tabela de estado.
  static Future<void> aplicar(Database db) async {
    await _criarTabelaEstado(db);
    await _criarTabelaLapides(db);

    for (final tabela in kSyncTables) {
      if (!await _tabelaExiste(db, tabela.nome)) continue;

      await _addColunaSegura(db, tabela.nome, SyncCols.id, 'TEXT');
      await _addColunaSegura(db, tabela.nome, SyncCols.usuarioId, 'TEXT');
      await _addColunaSegura(
        db,
        tabela.nome,
        SyncCols.versao,
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColunaSegura(
        db,
        tabela.nome,
        SyncCols.excluido,
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColunaSegura(
        db,
        tabela.nome,
        SyncCols.pendente,
        'INTEGER NOT NULL DEFAULT 1',
      );

      await _criarIndices(db, tabela.nome);
      await _preencherSyncIds(db, tabela.nome);

      // Antes dos gatilhos de proposito: com eles ja no lugar, este UPDATE
      // geraria versao nova para linha que ninguem editou.
      if (tabela.nome == _tabelaCategorias) {
        await _fixarIdsDeterministicos(db);
      }

      await _criarGatilhos(db, tabela.nome);
    }
  }

  /// Guarda o cursor do pull, o dono atual e o id deste aparelho.
  static Future<void> _criarTabelaEstado(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $kSyncEstadoTable (
        chave TEXT PRIMARY KEY,
        valor TEXT
      );
    ''');
  }

  static Future<void> _criarIndices(Database db, String tabela) async {
    // UNIQUE: duas linhas nunca compartilham identidade global. Em SQLite,
    // NULL nao colide com NULL, entao o indice pode nascer antes do backfill.
    await _executeSeguro(db, '''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_${tabela}_sync_id
      ON $tabela (${SyncCols.id});
    ''');

    // A consulta da fila de saida roda a cada sync; sem indice ela e um
    // full scan em lancamentos, que e a tabela maior do app.
    await _executeSeguro(db, '''
      CREATE INDEX IF NOT EXISTS idx_${tabela}_sync_pendente
      ON $tabela (${SyncCols.pendente}, ${SyncCols.versao});
    ''');
  }

  /// Gera UUID v4 para as linhas que ja existiam no aparelho.
  ///
  /// Feito em SQL, nao em Dart: sao potencialmente milhares de linhas em 26
  /// tabelas, e um UPDATE por tabela evita carregar tudo na memoria. A
  /// expressao com `randomblob` e avaliada por linha.
  ///
  /// As linhas existentes nascem com `sync_pendente = 1`, ou seja, o primeiro
  /// sync sobe a base local inteira. Isso e proposital: o aparelho que ja tem
  /// os dados e quem os leva para o servidor vazio.
  static Future<void> _preencherSyncIds(Database db, String tabela) async {
    final pendentes = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM $tabela WHERE ${SyncCols.id} IS NULL',
      ),
    );
    if (pendentes == null || pendentes == 0) return;

    final agora = DateTime.now().millisecondsSinceEpoch;

    await db.rawUpdate(
      '''
      UPDATE $tabela SET
        ${SyncCols.id} = ($_uuidSql),
        ${SyncCols.versao} = ?,
        ${SyncCols.pendente} = 1
      WHERE ${SyncCols.id} IS NULL
      ''',
      [agora],
    );
  }

  /// Tabela cujo `sync_id` e derivado do conteudo em vez de sorteado.
  static const String _tabelaCategorias = 'categorias_personalizadas';

  /// Namespace fixo do Vox Finance para os ids deterministicos (RFC 4122 v5).
  ///
  /// Qualquer UUID serviria, desde que **nunca** mude: e ele que faz dois
  /// aparelhos chegarem ao mesmo `sync_id` para a mesma categoria. Trocar
  /// este valor depois de alguem ter sincronizado duplicaria tudo de novo.
  static const String _namespaceVox = '1f1d4f8e-6c2a-4f7b-9a3d-2e5b8c0a7d41';

  /// Faz a mesma categoria nascer com o mesmo `sync_id` em todo aparelho.
  ///
  /// A migration V54 semeia 19 categorias em [_tabelaCategorias] -- 14 de
  /// despesa e 5 de receita. Com UUID v4, cada instalacao sorteia os seus, e
  /// duas instalacoes da mesma conta sobem dois conjuntos completos: nomes
  /// iguais, ids diferentes. O servidor so sabe casar linha por `sync_id`,
  /// entao guarda os dois, o usuario ve a lista dobrada, e nenhum sync
  /// posterior desfaz isso.
  ///
  /// Derivando o id de `nome|tipo_movimento`, os aparelhos chegam ao mesmo
  /// valor e o upsert funde em vez de duplicar. Vale tambem para categoria
  /// que o proprio usuario criou com o mesmo nome nos dois lados, que e o que
  /// ele esperaria de qualquer modo.
  static Future<void> _fixarIdsDeterministicos(Database db) async {
    final linhas = await db.query(
      _tabelaCategorias,
      columns: ['id', 'nome', 'tipo_movimento', SyncCols.id],
      orderBy: 'id',
    );

    // `sync_id` tem indice UNIQUE, e nada impede duas categorias com o mesmo
    // nome e tipo no mesmo aparelho -- a tabela nao tem constraint para isso.
    // Sem este mapa, a segunda colidiria e derrubaria a migration inteira.
    final ocupados = <String, Object?>{
      for (final l in linhas)
        if (l[SyncCols.id] != null) l[SyncCols.id] as String: l['id'],
    };

    for (final linha in linhas) {
      final nome = (linha['nome'] as String?)?.trim() ?? '';
      if (nome.isEmpty) continue;

      final derivado = _uuidV5(
        '$_tabelaCategorias|$nome|${linha['tipo_movimento']}',
      );

      final dono = ocupados[derivado];
      // Ja esta certo (a migration e idempotente), ou o id pertence a uma
      // homonima que chegou antes. Nos dois casos, nao mexe.
      if (dono != null) continue;

      ocupados.remove(linha[SyncCols.id]);
      ocupados[derivado] = linha['id'];

      await db.update(
        _tabelaCategorias,
        {SyncCols.id: derivado},
        where: 'id = ?',
        whereArgs: [linha['id']],
      );
    }
  }

  /// UUID v5 (RFC 4122): SHA-1 do namespace concatenado com o nome.
  ///
  /// Tem de sair no formato de UUID, com os bits de versao e variante
  /// corretos, e nao um hash qualquer: no Postgres `sync_id` e coluna do tipo
  /// `uuid`, e o servidor recusaria a linha.
  static String _uuidV5(String nome) {
    final bytes = <int>[
      ..._hexParaBytes(_namespaceVox.replaceAll('-', '')),
      ...utf8.encode(nome),
    ];

    final resumo = Uint8List.fromList(sha1.convert(bytes).bytes.sublist(0, 16));
    resumo[6] = (resumo[6] & 0x0f) | 0x50; // versao 5
    resumo[8] = (resumo[8] & 0x3f) | 0x80; // variante RFC 4122

    final hex = resumo.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  static List<int> _hexParaBytes(String hex) => [
        for (var i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ];

  /// Lapides das linhas apagadas fisicamente.
  ///
  /// O app apaga linha de verdade em dezenas de lugares (`DELETE FROM ...`),
  /// e reescrever todos eles para exclusao logica seria mexer em codigo que
  /// funciona. Em vez disso, um gatilho `AFTER DELETE` anota aqui o `sync_id`
  /// que morreu. A lapide e o que leva a exclusao para os outros aparelhos --
  /// sem ela, a linha apagada no celular reapareceria no sync seguinte.
  static Future<void> _criarTabelaLapides(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $kSyncLapidesTable (
        tabela TEXT NOT NULL,
        sync_id TEXT NOT NULL,
        versao INTEGER NOT NULL,
        usuario_id TEXT,
        PRIMARY KEY (tabela, sync_id)
      );
    ''');
  }

  /// Epoch em ms, em SQL.
  ///
  /// `strftime('%s')` so da segundos, e duas edicoes no mesmo segundo
  /// empatariam na hora de decidir qual versao e mais nova.
  static const String _agoraMs =
      "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";

  /// UUID v4 em SQL, avaliado por linha.
  static const String _uuidSql =
      "lower(hex(randomblob(4))) || '-' || "
      "lower(hex(randomblob(2))) || '-4' || "
      "substr(lower(hex(randomblob(2))), 2) || '-' || "
      "substr('89ab', abs(random()) % 4 + 1, 1) || "
      "substr(lower(hex(randomblob(2))), 2) || '-' || "
      "lower(hex(randomblob(6)))";

  /// Guarda que desliga os gatilhos enquanto o sync aplica o que baixou.
  ///
  /// Sem isso, aplicar uma linha vinda do servidor a marcaria como pendente e
  /// ela subiria de volta -- um pingue-pongue infinito entre app e API.
  static const String _naoEstaAplicando =
      "(SELECT valor FROM $kSyncEstadoTable "
      "WHERE chave = '$kSyncAplicandoChave') IS NULL";

  /// Gatilhos que capturam toda escrita feita pelo app.
  ///
  /// Este e o ponto que torna o sync viavel sem reescrever o app: as ~689
  /// chamadas SQL espalhadas em 33 arquivos continuam como estao, e o SQLite
  /// se encarrega de marcar a linha como pendente.
  ///
  /// Nao ha risco de recursao: o UPDATE de dentro do gatilho de UPDATE nao o
  /// dispara de novo porque `PRAGMA recursive_triggers` e OFF por padrao no
  /// SQLite, e o app nao liga essa pragma em lugar nenhum.
  static Future<void> _criarGatilhos(Database db, String tabela) async {
    // INSERT: a linha nasce com identidade, versao e pendente.
    await _executeSeguro(db, '''
      CREATE TRIGGER IF NOT EXISTS trg_${tabela}_sync_ins
      AFTER INSERT ON $tabela
      WHEN $_naoEstaAplicando
      BEGIN
        UPDATE $tabela SET
          ${SyncCols.id} = COALESCE(NEW.${SyncCols.id}, ($_uuidSql)),
          ${SyncCols.versao} = $_agoraMs,
          ${SyncCols.pendente} = 1,
          ${SyncCols.usuarioId} = COALESCE(
            NEW.${SyncCols.usuarioId},
            (SELECT valor FROM $kSyncEstadoTable
              WHERE chave = '$kSyncDonoChave')
          )
        WHERE rowid = NEW.rowid;
      END;
    ''');

    // UPDATE: nova versao, volta para a fila de saida.
    await _executeSeguro(db, '''
      CREATE TRIGGER IF NOT EXISTS trg_${tabela}_sync_upd
      AFTER UPDATE ON $tabela
      WHEN $_naoEstaAplicando
      BEGIN
        UPDATE $tabela SET
          ${SyncCols.versao} = $_agoraMs,
          ${SyncCols.pendente} = 1
        WHERE rowid = NEW.rowid;
      END;
    ''');

    // DELETE: vira lapide, para a exclusao poder viajar.
    await _executeSeguro(db, '''
      CREATE TRIGGER IF NOT EXISTS trg_${tabela}_sync_del
      AFTER DELETE ON $tabela
      WHEN OLD.${SyncCols.id} IS NOT NULL AND $_naoEstaAplicando
      BEGIN
        INSERT OR REPLACE INTO $kSyncLapidesTable
          (tabela, sync_id, versao, usuario_id)
        VALUES ('$tabela', OLD.${SyncCols.id}, $_agoraMs,
                OLD.${SyncCols.usuarioId});
      END;
    ''');
  }

  static Future<bool> _tabelaExiste(Database db, String tabela) async {
    final r = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? LIMIT 1",
      [tabela],
    );
    return r.isNotEmpty;
  }

  static Future<void> _addColunaSegura(
    Database db,
    String tabela,
    String coluna,
    String definicao,
  ) async {
    final info = await db.rawQuery('PRAGMA table_info($tabela);');
    final existe = info.any(
      (c) => (c['name'] as String).toLowerCase() == coluna.toLowerCase(),
    );
    if (existe) return;
    await db.execute('ALTER TABLE $tabela ADD COLUMN $coluna $definicao;');
  }

  static Future<void> _executeSeguro(Database db, String sql) async {
    try {
      await db.execute(sql);
    } catch (_) {
      // Indice em tabela que ainda nao tem a coluna: a proxima abertura pega.
    }
  }
}
