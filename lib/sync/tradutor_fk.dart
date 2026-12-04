import 'package:sqflite/sqflite.dart';

import 'sync_registry.dart';

/// O resultado de traduzir uma linha. Tipo fechado de proposito: quem traduz
/// e **obrigado** a decidir o que fazer quando a linha pai nao existe.
sealed class Traducao {
  const Traducao();
}

/// Traduziu tudo. [dados] esta pronto para subir ou para gravar.
class TraducaoPronta extends Traducao {
  final Map<String, Object?> dados;
  const TraducaoPronta(this.dados);
}

/// Falta a linha pai. A linha nao pode ser aplicada agora.
///
/// A alternativa seria anular a FK para a linha "caber". Em dado financeiro
/// isso significa lancamento sem conta: um numero que some de todo relatorio
/// sem ninguem notar que sumiu. Por isso este caso tem tipo proprio.
class TraducaoFaltaPai extends Traducao {
  /// Coluna que nao deu para traduzir, ex. `id_conta`.
  final String coluna;

  /// Tabela da linha pai que falta, ex. `conta_bancaria`.
  final String tabelaPai;

  /// A referencia que nao foi encontrada: `id` local na subida, `sync_id` na
  /// descida.
  final Object? referencia;

  const TraducaoFaltaPai({
    required this.coluna,
    required this.tabelaPai,
    required this.referencia,
  });

  @override
  String toString() => '$coluna -> $tabelaPai/$referencia nao existe aqui';
}

/// Traduz as 47 FKs do app entre o `id` INTEGER local e o `sync_id` global.
///
/// Este e o ponto do sync em que um erro nao da erro: uma FK traduzida para o
/// numero errado aponta para **outra** linha que existe, e o app mostra a
/// despesa no cartao do vizinho sem reclamar de nada. Daí o tipo fechado em
/// [Traducao] e os testes dedicados.
///
/// Vive por rodada de sync. O cache guarda **so acertos**: um "nao achei"
/// nunca e memorizado, porque a linha pai pode chegar mais adiante na mesma
/// rodada e o segundo lookup precisa ir ao banco de novo.
class TradutorFk {
  final DatabaseExecutor db;

  final Map<String, Map<int, String>> _localParaSync = {};
  final Map<String, Map<String, int>> _syncParaLocal = {};

  TradutorFk(this.db);

  /// Prepara uma linha lida do banco local para subir.
  ///
  /// Tira o que nao pode viajar -- a PK local, as colunas do motor de sync, as
  /// colunas que sao so deste aparelho -- e troca cada FK pelo `sync_id` da
  /// linha referenciada.
  Future<Traducao> paraRede(SyncTable tabela, Map<String, Object?> linha) async {
    final dados = <String, Object?>{};

    for (final entrada in linha.entries) {
      final coluna = entrada.key;

      // A PK local nao viaja: `lancamentos.id = 1` e um lancamento diferente
      // em cada aparelho. A excecao e quando a PK tambem e FK
      // (`investimento_cdi_config.id_carteira`); ali ela desce no `else` e
      // sobe traduzida como qualquer outra FK.
      if (coluna == tabela.pk && !tabela.fks.containsKey(coluna)) continue;
      if (SyncCols.todas.contains(coluna)) continue;
      if (tabela.colunasLocais.contains(coluna)) continue;

      final tabelaPai = tabela.fks[coluna];
      if (tabelaPai == null) {
        dados[coluna] = _valorSeguro(tabela.nome, coluna, entrada.value);
        continue;
      }

      final valor = entrada.value;
      if (valor == null) {
        dados[coluna] = null;
        continue;
      }

      final syncId = await syncIdDe(tabelaPai, (valor as num).toInt());
      if (syncId == null) {
        return TraducaoFaltaPai(
          coluna: coluna,
          tabelaPai: tabelaPai,
          referencia: valor,
        );
      }
      dados[coluna] = syncId;
    }

    return TraducaoPronta(dados);
  }

  /// Prepara os dados recebidos da rede para gravar no banco local.
  ///
  /// Troca cada FK, que vem como `sync_id`, pelo `id` local da linha pai. Se a
  /// linha pai nao existe neste aparelho, devolve [TraducaoFaltaPai] -- e quem
  /// chamou manda a linha para a fila de entrada.
  ///
  /// Colunas desconhecidas sao descartadas: se um aparelho com versao mais
  /// nova do app mandar uma coluna que este ainda nao tem, o INSERT falharia
  /// inteiro. Descartar perde aquela coluna; falhar perderia a linha.
  Future<Traducao> paraLocal(
    SyncTable tabela,
    Map<String, Object?> dados, {
    required Set<String> colunasExistentes,
  }) async {
    final linha = <String, Object?>{};

    for (final entrada in dados.entries) {
      final coluna = entrada.key;
      if (!colunasExistentes.contains(coluna)) continue;
      if (SyncCols.todas.contains(coluna)) continue;

      final tabelaPai = tabela.fks[coluna];
      if (tabelaPai == null) {
        linha[coluna] = _paraSqlite(entrada.value);
        continue;
      }

      final valor = entrada.value;
      if (valor == null) {
        linha[coluna] = null;
        continue;
      }

      // O celular antigo subiu o id INTEGER local (1, 16) em vez do sync_id.
      // Tratar isso como "pai ausente" enfileirava o lançamento e a página
      // inteira deixava de aparecer. Guarda o número; o próximo envio do
      // celular, já traduzido, corrige o vínculo.
      if (!_pareceSyncId(valor)) {
        linha[coluna] = valor is num ? valor.toInt() : int.tryParse('$valor');
        continue;
      }

      final idLocal = await idLocalDe(tabelaPai, '$valor');
      if (idLocal == null) {
        return TraducaoFaltaPai(
          coluna: coluna,
          tabelaPai: tabelaPai,
          referencia: valor,
        );
      }
      linha[coluna] = idLocal;
    }

    return TraducaoPronta(linha);
  }

  /// `id` local -> `sync_id`.
  Future<String?> syncIdDe(String tabela, int idLocal) async {
    final cache = _localParaSync.putIfAbsent(tabela, () => {});
    final guardado = cache[idLocal];
    if (guardado != null) return guardado;

    final pk = kSyncTabelasPorNome[tabela]?.pk ?? 'id';
    final r = await db.query(
      tabela,
      columns: [SyncCols.id],
      where: '$pk = ?',
      whereArgs: [idLocal],
      limit: 1,
    );
    if (r.isEmpty) return null;

    final syncId = r.first[SyncCols.id] as String?;
    if (syncId == null) return null;

    cache[idLocal] = syncId;
    return syncId;
  }

  /// `sync_id` -> `id` local.
  Future<int?> idLocalDe(String tabela, String syncId) async {
    final cache = _syncParaLocal.putIfAbsent(tabela, () => {});
    final guardado = cache[syncId];
    if (guardado != null) return guardado;

    final pk = kSyncTabelasPorNome[tabela]?.pk ?? 'id';
    final r = await db.query(
      tabela,
      columns: [pk],
      where: '${SyncCols.id} = ?',
      whereArgs: [syncId],
      limit: 1,
    );
    if (r.isEmpty) return null;

    final idLocal = (r.first[pk] as num?)?.toInt();
    if (idLocal == null) return null;

    cache[syncId] = idLocal;
    return idLocal;
  }

  /// Guarda uma linha que acabou de ser gravada, para o proximo filho do mesmo
  /// lote nao precisar ir ao banco.
  void memorizar(String tabela, String syncId, int idLocal) {
    _syncParaLocal.putIfAbsent(tabela, () => {})[syncId] = idLocal;
    _localParaSync.putIfAbsent(tabela, () => {})[idLocal] = syncId;
  }

  /// Esquece o que sabia de uma tabela. Usado quando uma linha e apagada.
  void esquecer(String tabela) {
    _syncParaLocal.remove(tabela);
    _localParaSync.remove(tabela);
  }

  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  bool _pareceSyncId(Object valor) => _uuid.hasMatch(valor.toString());

  /// O JSON traz `true`/`false`. O SQLite do navegador recusa bool numa coluna
  /// INTEGER e a linha inteira deixa de ser gravada.
  Object? _paraSqlite(Object? valor) {
    if (valor is bool) return valor ? 1 : 0;
    return valor;
  }

  /// Nenhuma tabela do sync tem coluna BLOB hoje, e `jsonEncode` morreria com
  /// uma. Falhar aqui, nomeando tabela e coluna, e melhor que subir bytes
  /// serializados de um jeito que a descida nao desfaz.
  Object? _valorSeguro(String tabela, String coluna, Object? valor) {
    if (valor == null ||
        valor is num ||
        valor is String ||
        valor is bool) {
      return valor;
    }
    throw StateError(
      'sync: $tabela.$coluna tem tipo ${valor.runtimeType}, que nao atravessa '
      'JSON. Decida como ele viaja antes de incluir a coluna no sync.',
    );
  }
}
