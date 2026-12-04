import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'sync_api_cliente.dart';
import 'sync_contratos.dart';
import 'sync_erros.dart';
import 'sync_identidade.dart';
import 'sync_registry.dart';
import 'tradutor_fk.dart';

/// O que uma rodada de sync fez. Nada aqui e exception: um app offline-first
/// passa a maior parte do tempo sem rede, e isso nao e erro.
class ResultadoSync {
  /// Linhas que o servidor aceitou.
  final int subiu;

  /// Linhas vindas do servidor que foram gravadas aqui.
  final int baixou;

  /// Linhas em que o servidor tinha versao mais nova; a dele prevaleceu.
  final int conflitos;

  /// Linhas esperando a linha pai aparecer. Ficam na fila de entrada.
  final int naFila;

  /// Linhas locais cuja linha pai foi apagada aqui: nao da para subir sem
  /// criar FK pendurada no servidor tambem.
  final int orfasLocais;

  /// Recusas do servidor. Sao bug, nao caso de uso: o app so manda tabela da
  /// allowlist e uuid que ele mesmo gerou. Ficam visiveis de proposito.
  final List<Recusa> recusadas;

  /// Por que a rodada parou antes do fim, se parou.
  final SyncErro? erro;

  const ResultadoSync({
    this.subiu = 0,
    this.baixou = 0,
    this.conflitos = 0,
    this.naFila = 0,
    this.orfasLocais = 0,
    this.recusadas = const [],
    this.erro,
  });

  bool get ok => erro == null;

  @override
  String toString() => 'sync(subiu: $subiu, baixou: $baixou, '
      'conflitos: $conflitos, fila: $naFila, orfas: $orfasLocais'
      '${recusadas.isEmpty ? '' : ', recusadas: ${recusadas.length}'}'
      '${erro == null ? '' : ', erro: ${erro!.mensagem}'})';
}

/// O motor de sync: sobe o que mudou aqui, baixa o que mudou la, e aplica.
///
/// Desenho em uma frase: **o SQLite local continua sendo a fonte de verdade da
/// UI**. As ~689 consultas do app nao sabem que o sync existe; os gatilhos da
/// v63 marcam o que mudou, e este motor leva e traz.
///
/// A ordem e sempre subir antes de baixar. Assim, quando ha conflito, a
/// resposta do envio ja traz a versao do servidor e o app se alinha na mesma
/// rodada, em vez de ficar uma rodada inteira mostrando um numero que o
/// servidor ja descartou.
class SyncMotor {
  final Database db;
  final SyncApi api;
  final SyncIdentidade identidade;

  /// Linhas por envio. Bem abaixo do limite de 1000 da API: lote menor
  /// significa menos trabalho perdido quando a rede cai no meio.
  final int tamanhoLote;

  /// Linhas por pagina de pull.
  final int limitePull;

  /// Teto de idas e voltas numa rodada.
  ///
  /// Nao e para o caso normal, e para o caso em que um bug fizesse o cursor
  /// nao avancar: sem teto, a rodada giraria para sempre consumindo bateria e
  /// dados do usuario.
  final int maxPaginas;

  SyncMotor({
    required this.db,
    required this.api,
    required this.identidade,
    this.tamanhoLote = 300,
    this.limitePull = 500,
    this.maxPaginas = 100,
  });

  /// Roda uma rodada completa.
  Future<ResultadoSync> sincronizar() async {
    final uid = await identidade.uid();
    if (uid == null || uid.isEmpty) {
      return const ResultadoSync(erro: SyncSemSessao());
    }

    final dono = await _lerEstado(kSyncDonoChave);
    if (dono != null && dono != uid) {
      return ResultadoSync(erro: SyncDonoDiferente(dono, uid));
    }

    final aparelho = await _idDesteAparelho();

    try {
      if (dono == null) await _assumirDono(uid);

      final envio = await _subir(aparelho: aparelho, uid: uid);
      final descida = await _baixar(aparelho: aparelho, uid: uid);
      final fila = await _tamanhoDaFila();

      return ResultadoSync(
        subiu: envio.subiu,
        baixou: descida.baixou + envio.aplicadasDeConflito,
        conflitos: envio.conflitos,
        naFila: fila,
        orfasLocais: envio.orfas,
        recusadas: envio.recusadas,
        erro: descida.falha == null ? null : SyncErroHttp(0, descida.falha!),
      );
    } on SyncErro catch (e) {
      // Sem rede e o caso comum, nao excecao de verdade. O que ja foi aplicado
      // antes da falha fica aplicado: cada pagina tem a sua transacao.
      return ResultadoSync(erro: e, naFila: await _tamanhoDaFila());
    } catch (e) {
      return ResultadoSync(
        erro: SyncErroHttp(0, '$e'),
        naFila: await _tamanhoDaFila(),
      );
    }
  }

  // ------------------------------------------------------------------ subida

  Future<_ResultadoEnvio> _subir({
    required String aparelho,
    required String uid,
  }) async {
    var subiu = 0;
    var conflitos = 0;
    var aplicadasDeConflito = 0;
    var orfas = 0;
    final recusadas = <Recusa>[];

    for (var volta = 0; volta < maxPaginas; volta++) {
      final lote = await _coletarEnvio(uid);
      orfas = lote.orfas;
      if (lote.mudancas.isEmpty) break;

      final resposta = await api.enviar(
        aparelho: aparelho,
        mudancas: lote.mudancas,
      );

      recusadas.addAll(resposta.recusadas);
      conflitos += resposta.conflitos.length;
      subiu += resposta.aceitas;

      // Quem o servidor nao recusou nem venceu em versao, ele aceitou. A API
      // devolve so a contagem das aceitas, entao o conjunto sai por exclusao.
      final naoAceitas = <String>{
        for (final r in resposta.recusadas) '${r.tabela}/${r.syncId}',
        for (final c in resposta.conflitos) '${c.tabela}/${c.syncId}',
      };

      final aceitas = lote.mudancas
          .where((m) => !naoAceitas.contains('${m.tabela}/${m.syncId}'))
          .toList(growable: false);

      aplicadasDeConflito += await _fecharEnvio(
        aceitas: aceitas,
        conflitos: resposta.conflitos,
        uid: uid,
      );

      // Uma recusa nao se resolve tentando de novo; se o lote inteiro foi
      // recusado, insistir giraria para sempre.
      if (aceitas.isEmpty && resposta.conflitos.isEmpty) break;
      if (lote.mudancas.length < tamanhoLote) break;
    }

    return _ResultadoEnvio(
      subiu: subiu,
      conflitos: conflitos,
      aplicadasDeConflito: aplicadasDeConflito,
      orfas: orfas,
      recusadas: recusadas,
    );
  }

  /// Le a fila de saida e monta o lote.
  Future<_Lote> _coletarEnvio(String uid) async {
    final tradutor = TradutorFk(db);
    final mudancas = <Mudanca>[];
    var orfas = 0;

    // Alteracoes, pai antes de filho: o servidor nao valida FK, mas o outro
    // aparelho aplica nesta ordem e agradece.
    for (final tabela in kSyncTables) {
      if (mudancas.length >= tamanhoLote) break;
      if (!await _tabelaExiste(tabela.nome)) continue;

      final linhas = await db.query(
        tabela.nome,
        where: '${SyncCols.pendente} = 1 AND ${SyncCols.id} IS NOT NULL',
        orderBy: SyncCols.versao,
        limit: tamanhoLote - mudancas.length,
      );

      for (final linha in linhas) {
        final Traducao traducao;
        try {
          traducao = await tradutor.paraRede(tabela, linha);
        } on StateError {
          // Coluna com tipo que nao atravessa JSON. Melhor a linha ficar
          // parada e visivel do que subir deformada.
          orfas++;
          continue;
        }

        switch (traducao) {
          case TraducaoFaltaPai():
            // A linha pai foi apagada aqui, mas a filha sobrou. Subir criaria
            // a mesma inconsistencia no servidor.
            orfas++;
          case TraducaoPronta(dados: final dados):
            mudancas.add(Mudanca(
              tabela: tabela.nome,
              syncId: linha[SyncCols.id] as String,
              versao: (linha[SyncCols.versao] as num).toInt(),
              dados: dados,
            ));
        }
      }
    }

    // Lapides em ordem inversa: filho antes de pai, para o outro aparelho
    // nunca ficar, nem por um instante, com filho apontando para pai morto.
    if (mudancas.length < tamanhoLote) {
      final lapides = await db.query(
        kSyncLapidesTable,
        orderBy: 'versao',
        limit: tamanhoLote - mudancas.length,
      );

      final ordem = {
        for (var i = 0; i < kSyncTables.length; i++) kSyncTables[i].nome: i,
      };
      final ordenadas = lapides.toList()
        ..sort((a, b) => (ordem[b['tabela']] ?? -1)
            .compareTo(ordem[a['tabela']] ?? -1));

      for (final l in ordenadas) {
        mudancas.add(Mudanca(
          tabela: l['tabela'] as String,
          syncId: l['sync_id'] as String,
          versao: (l['versao'] as num).toInt(),
          excluido: true,
        ));
      }
    }

    return _Lote(mudancas: mudancas, orfas: orfas);
  }

  /// Baixa a fila de saida do que foi aceito, e aplica o que perdeu conflito.
  ///
  /// Tudo com a guarda ligada, e por um motivo que ja custou caro em outros
  /// projetos: o gatilho de UPDATE marca `sync_pendente = 1` em **qualquer**
  /// update. Limpar a fila de saida sem a guarda a encheria de novo, e o app
  /// subiria as mesmas linhas para sempre.
  Future<int> _fecharEnvio({
    required List<Mudanca> aceitas,
    required List<Mudanca> conflitos,
    required String uid,
  }) async {
    if (aceitas.isEmpty && conflitos.isEmpty) return 0;

    var aplicadas = 0;

    await db.transaction((txn) async {
      await _ligarGuarda(txn);
      try {
        for (final m in aceitas) {
          if (m.excluido) {
            await txn.delete(
              kSyncLapidesTable,
              where: 'tabela = ? AND sync_id = ?',
              whereArgs: [m.tabela, m.syncId],
            );
          } else {
            await txn.update(
              m.tabela,
              {SyncCols.pendente: 0},
              where: '${SyncCols.id} = ? AND ${SyncCols.versao} = ?',
              // A versao entra no WHERE: se o usuario editou a linha de novo
              // enquanto o envio estava na rede, aquela edicao e mais nova e
              // precisa continuar na fila de saida.
              whereArgs: [m.syncId, m.versao],
            );
          }
        }

        final tradutor = TradutorFk(txn);
        for (final m in conflitos) {
          final r = await _aplicarUma(txn, tradutor, m, uid);
          if (r == _Efeito.aplicada) aplicadas++;
        }
      } finally {
        await _desligarGuarda(txn);
      }
    });

    return aplicadas;
  }

  // ------------------------------------------------------------------ descida

  Future<_ResultadoDescida> _baixar({
    required String aparelho,
    required String uid,
  }) async {
    var baixou = 0;

    for (var pagina = 0; pagina < maxPaginas; pagina++) {
      final cursor = await _lerCursor();
      final resposta = await api.receber(
        cursor: cursor,
        limite: limitePull,
        aparelho: aparelho,
      );

      String? falha;
      if (resposta.mudancas.isNotEmpty) {
        final aplicada = await _aplicarPagina(resposta.mudancas, uid);
        baixou += aplicada.gravadas;
        falha = aplicada.falha;
      }

      // O cursor so avanca depois de a pagina estar gravada. Se o app morrer
      // no meio, a pagina volta inteira no proximo sync -- aplicar duas vezes
      // a mesma versao nao muda nada, perder uma linha mudaria.
      // Uma linha que nao coube tambem segura o cursor: ela volta na proxima
      // rodada, e o que ja foi gravado permanece.
      if (falha == null && resposta.cursor > cursor) {
        await _gravarCursor(resposta.cursor);
      }
      if (falha != null) {
        return _ResultadoDescida(baixou: baixou, falha: falha);
      }

      if (!resposta.temMais) break;
      if (resposta.cursor <= cursor) break; // cursor travado: nao gira em vao
    }

    return _ResultadoDescida(baixou: baixou);
  }

  /// Aplica uma pagina numa transacao, com os gatilhos desligados.
  ///
  /// A guarda e global ao banco, nao por conexao. Estar dentro de
  /// `db.transaction` e o que torna isso seguro: o sqflite serializa as outras
  /// operacoes da mesma conexao, entao uma escrita da UI nao acontece com a
  /// guarda ligada e nao passa despercebida pelos gatilhos.
  Future<({int gravadas, String? falha})> _aplicarPagina(
    List<Mudanca> mudancas,
    String uid,
  ) async {
    var aplicadas = 0;
    String? falha;

    await db.transaction((txn) async {
      await _ligarGuarda(txn);
      try {
        final tradutor = TradutorFk(txn);

        final ordem = {
          for (var i = 0; i < kSyncTables.length; i++) kSyncTables[i].nome: i,
        };

        final lapides = mudancas.where((m) => m.excluido).toList()
          ..sort((a, b) =>
              (ordem[b.tabela] ?? -1).compareTo(ordem[a.tabela] ?? -1));
        final upserts = mudancas.where((m) => !m.excluido).toList()
          ..sort((a, b) =>
              (ordem[a.tabela] ?? 1 << 30).compareTo(ordem[b.tabela] ?? 1 << 30));

        // Exclusao primeiro: se a pagina apaga um pai e insere um filho dele,
        // aplicar nesta ordem manda o filho para a fila de entrada, onde ele
        // fica visivel. A ordem inversa gravaria o filho e logo apagaria o
        // pai, deixando FK pendurada que ninguem percebe.
        //
        // Uma linha que o SQLite recusa nao desfaz as outras: o cartao que
        // coube fica na tela mesmo se um lancamento mais adiante nao couber.
        Future<void> aplicar(Mudanca m) async {
          try {
            if (await _aplicarUma(txn, tradutor, m, uid) == _Efeito.aplicada) {
              aplicadas++;
            }
          } catch (e) {
            falha ??= '${m.tabela}/${m.syncId}: $e';
          }
        }

        for (final m in lapides) {
          await aplicar(m);
        }
        for (final m in upserts) {
          await aplicar(m);
        }

        try {
          aplicadas += await _drenarFila(txn, tradutor, uid);
        } catch (e) {
          falha ??= 'fila: $e';
        }
      } finally {
        await _desligarGuarda(txn);
      }
    });

    return (gravadas: aplicadas, falha: falha);
  }

  /// Aplica uma linha. Assume guarda ligada e transacao aberta.
  Future<_Efeito> _aplicarUma(
    Transaction txn,
    TradutorFk tradutor,
    Mudanca m,
    String uid, {
    bool vindaDaFila = false,
  }) async {
    final tabela = kSyncTabelasPorNome[m.tabela];
    if (tabela == null) return _Efeito.tabelaDesconhecida;
    if (!await _tabelaExiste(tabela.nome, txn)) {
      return _Efeito.tabelaDesconhecida;
    }

    final existentes = await txn.query(
      tabela.nome,
      columns: [tabela.pk, SyncCols.versao],
      where: '${SyncCols.id} = ?',
      whereArgs: [m.syncId],
      limit: 1,
    );
    final atual = existentes.isEmpty ? null : existentes.first;

    if (atual != null) {
      final versaoLocal = (atual[SyncCols.versao] as num?)?.toInt() ?? 0;
      // Mais antiga que a nossa: a nossa e que vai subir e vencer. Mesma
      // versao passa, para reaplicar ser inofensivo.
      if (m.versao < versaoLocal) return _Efeito.maisAntiga;
    }

    if (m.excluido) {
      if (atual != null) {
        await txn.delete(
          tabela.nome,
          where: '${SyncCols.id} = ?',
          whereArgs: [m.syncId],
        );
        tradutor.esquecer(tabela.nome);
      }
      // Lapide manda embora tambem o que estava esperando por esta linha.
      await txn.delete(
        kSyncFilaEntradaTable,
        where: 'tabela = ? AND sync_id = ?',
        whereArgs: [m.tabela, m.syncId],
      );
      return atual == null ? _Efeito.ignorada : _Efeito.aplicada;
    }

    final traducao = await tradutor.paraLocal(
      tabela,
      m.dados,
      colunasExistentes: await _colunasDe(tabela.nome, txn),
    );

    switch (traducao) {
      case TraducaoFaltaPai(
          coluna: final coluna,
          tabelaPai: final pai,
          referencia: final ref,
        ):
        await _enfileirar(txn, m, '$coluna -> $pai/$ref', vindaDaFila);
        return _Efeito.faltaPai;

      case TraducaoPronta(dados: final linha):
        final completa = {
          ...linha,
          SyncCols.id: m.syncId,
          SyncCols.usuarioId: uid,
          SyncCols.versao: m.versao,
          SyncCols.excluido: 0,
          // Veio do servidor: nao ha o que devolver para ele.
          SyncCols.pendente: 0,
        };

        if (atual != null) {
          await txn.update(
            tabela.nome,
            completa,
            where: '${SyncCols.id} = ?',
            whereArgs: [m.syncId],
          );
          final idLocal = (atual[tabela.pk] as num).toInt();
          tradutor.memorizar(tabela.nome, m.syncId, idLocal);
        } else {
          // Tabela semeada no navegador (bluminers usa id_carteira = 1) não
          // tem sync_id ainda. Inserir de novo estoura a PK e desfaz a
          // transação inteira: cartões e lançamentos somem juntos.
          final pkValor = linha[tabela.pk];
          if (tabela.pk != 'id' && pkValor is num) {
            final ocupada = await txn.query(
              tabela.nome,
              columns: [tabela.pk],
              where: '${tabela.pk} = ?',
              whereArgs: [pkValor],
              limit: 1,
            );
            if (ocupada.isNotEmpty) {
              await txn.update(
                tabela.nome,
                completa,
                where: '${tabela.pk} = ?',
                whereArgs: [pkValor],
              );
              tradutor.memorizar(tabela.nome, m.syncId, pkValor.toInt());
              await txn.delete(
                kSyncFilaEntradaTable,
                where: 'tabela = ? AND sync_id = ?',
                whereArgs: [m.tabela, m.syncId],
              );
              return _Efeito.aplicada;
            }
          }
          final idLocal = await txn.insert(tabela.nome, completa);
          tradutor.memorizar(tabela.nome, m.syncId, idLocal);
        }

        await txn.delete(
          kSyncFilaEntradaTable,
          where: 'tabela = ? AND sync_id = ?',
          whereArgs: [m.tabela, m.syncId],
        );
        return _Efeito.aplicada;
    }
  }

  // ------------------------------------------------------------ fila de entrada

  Future<void> _enfileirar(
    Transaction txn,
    Mudanca m,
    String falta,
    bool vindaDaFila,
  ) async {
    final anterior = vindaDaFila
        ? Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT tentativas FROM $kSyncFilaEntradaTable '
            'WHERE tabela = ? AND sync_id = ?',
            [m.tabela, m.syncId],
          ))
        : 0;

    await txn.insert(
      kSyncFilaEntradaTable,
      {
        'tabela': m.tabela,
        'sync_id': m.syncId,
        'versao': m.versao,
        'excluido': m.excluido ? 1 : 0,
        'dados': jsonEncode(m.dados),
        'falta': falta,
        'tentativas': (anterior ?? 0) + (vindaDaFila ? 1 : 0),
        'recebido_em': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Tenta aplicar de novo o que estava esperando pai.
  ///
  /// Repete enquanto houver progresso: aplicar um pai pode destravar um filho
  /// que destrava um neto, e a fila nao esta em ordem topologica.
  Future<int> _drenarFila(
    Transaction txn,
    TradutorFk tradutor,
    String uid,
  ) async {
    var aplicadas = 0;

    for (var volta = 0; volta < kSyncTables.length; volta++) {
      final espera = await txn.query(kSyncFilaEntradaTable, orderBy: 'versao');
      if (espera.isEmpty) break;

      var progresso = 0;
      for (final linha in espera) {
        final m = Mudanca(
          tabela: linha['tabela'] as String,
          syncId: linha['sync_id'] as String,
          versao: (linha['versao'] as num).toInt(),
          excluido: (linha['excluido'] as num).toInt() == 1,
          dados: (jsonDecode(linha['dados'] as String) as Map)
              .cast<String, Object?>(),
        );

        final efeito =
            await _aplicarUma(txn, tradutor, m, uid, vindaDaFila: true);

        if (efeito == _Efeito.aplicada) {
          aplicadas++;
          progresso++;
        } else if (efeito != _Efeito.faltaPai) {
          // Mais antiga, tabela que este app nao conhece: nao e para ficar
          // ocupando a fila para sempre.
          await txn.delete(
            kSyncFilaEntradaTable,
            where: 'tabela = ? AND sync_id = ?',
            whereArgs: [m.tabela, m.syncId],
          );
          progresso++;
        }
      }

      if (progresso == 0) break;
    }

    return aplicadas;
  }

  /// Quantas linhas seguem esperando. O app pode mostrar isso: sao dados que
  /// chegaram e nao estao na tela.
  Future<int> _tamanhoDaFila() async {
    if (!await _tabelaExiste(kSyncFilaEntradaTable)) return 0;
    return Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM $kSyncFilaEntradaTable'),
        ) ??
        0;
  }

  /// As linhas que chegaram e nao puderam entrar, para a UI explicar o que
  /// falta em vez de so mostrar um numero.
  Future<List<Map<String, Object?>>> pendenciasDaFila() async {
    if (!await _tabelaExiste(kSyncFilaEntradaTable)) return const [];
    return db.query(kSyncFilaEntradaTable, orderBy: 'tentativas DESC, versao');
  }

  // -------------------------------------------------------------------- estado

  /// Marca as linhas que existiam antes de alguem logar como sendo desta conta.
  ///
  /// Com a guarda ligada: sem ela, este UPDATE passaria pelos gatilhos e
  /// reescreveria `sync_versao` de toda a base local com a hora de agora,
  /// perdendo a informacao de quando cada linha mudou de verdade.
  Future<void> _assumirDono(String uid) async {
    await db.transaction((txn) async {
      await _ligarGuarda(txn);
      try {
        for (final tabela in kSyncTables) {
          if (!await _tabelaExiste(tabela.nome, txn)) continue;
          await txn.update(
            tabela.nome,
            {SyncCols.usuarioId: uid},
            where: '${SyncCols.usuarioId} IS NULL',
          );
        }
        await txn.update(
          kSyncLapidesTable,
          {'usuario_id': uid},
          where: 'usuario_id IS NULL',
        );
      } finally {
        await _desligarGuarda(txn);
      }
    });

    await _gravarEstado(kSyncDonoChave, uid);
  }

  Future<String> _idDesteAparelho() async {
    final guardado = await _lerEstado(kSyncAparelhoChave);
    if (guardado != null && guardado.isNotEmpty) return guardado;

    final novo = _uuidV4();
    await _gravarEstado(kSyncAparelhoChave, novo);
    return novo;
  }

  Future<int> _lerCursor() async =>
      int.tryParse(await _lerEstado(kSyncCursorChave) ?? '') ?? 0;

  Future<void> _gravarCursor(int valor) =>
      _gravarEstado(kSyncCursorChave, '$valor');

  Future<String?> _lerEstado(String chave) async {
    final r = await db.query(
      kSyncEstadoTable,
      columns: ['valor'],
      where: 'chave = ?',
      whereArgs: [chave],
      limit: 1,
    );
    return r.isEmpty ? null : r.first['valor'] as String?;
  }

  Future<void> _gravarEstado(String chave, String valor) => db.insert(
        kSyncEstadoTable,
        {'chave': chave, 'valor': valor},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> _ligarGuarda(DatabaseExecutor txn) => txn.insert(
        kSyncEstadoTable,
        {'chave': kSyncAplicandoChave, 'valor': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> _desligarGuarda(DatabaseExecutor txn) => txn.delete(
        kSyncEstadoTable,
        where: 'chave = ?',
        whereArgs: [kSyncAplicandoChave],
      );

  // ------------------------------------------------------------------ esquema

  final Map<String, Set<String>> _colunas = {};
  final Map<String, bool> _existe = {};

  Future<Set<String>> _colunasDe(String tabela, DatabaseExecutor ex) async {
    final guardado = _colunas[tabela];
    if (guardado != null) return guardado;

    final info = await ex.rawQuery('PRAGMA table_info($tabela);');
    final nomes = info.map((c) => c['name'] as String).toSet();
    _colunas[tabela] = nomes;
    return nomes;
  }

  Future<bool> _tabelaExiste(String tabela, [DatabaseExecutor? ex]) async {
    final guardado = _existe[tabela];
    if (guardado != null) return guardado;

    final r = await (ex ?? db).rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? LIMIT 1",
      [tabela],
    );
    final existe = r.isNotEmpty;
    _existe[tabela] = existe;
    return existe;
  }
}

enum _Efeito { aplicada, ignorada, maisAntiga, faltaPai, tabelaDesconhecida }

class _Lote {
  final List<Mudanca> mudancas;
  final int orfas;
  const _Lote({required this.mudancas, required this.orfas});
}

class _ResultadoEnvio {
  final int subiu;
  final int conflitos;
  final int aplicadasDeConflito;
  final int orfas;
  final List<Recusa> recusadas;

  const _ResultadoEnvio({
    required this.subiu,
    required this.conflitos,
    required this.aplicadasDeConflito,
    required this.orfas,
    required this.recusadas,
  });
}

class _ResultadoDescida {
  final int baixou;
  final String? falha;
  const _ResultadoDescida({required this.baixou, this.falha});
}

/// UUID v4 para o id deste aparelho. Gerado uma vez e guardado.
String _uuidV4() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;

  String hex(int de, int ate) => b
      .sublist(de, ate)
      .map((x) => x.toRadixString(16).padLeft(2, '0'))
      .join();

  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}
