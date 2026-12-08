import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/sync/sync_contratos.dart';
import 'package:vox_finance/sync/sync_erros.dart';
import 'package:vox_finance/sync/sync_identidade.dart';
import 'package:vox_finance/sync/sync_motor.dart';
import 'package:vox_finance/sync/sync_registry.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

import 'api_falsa.dart';

/// O motor e quem liga o banco local a API. Os gatilhos da v63 dizem o que
/// mudou; a API guarda; e aqui no meio ficam as tres coisas que podem
/// corromper dado financeiro em silencio: FK traduzida errada, linha aplicada
/// que volta a subir num pingue-pongue sem fim, e cursor que avanca sobre
/// linha que nao foi gravada.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  const uid = 'uid-de-teste';

  late Directory dir;
  late Database db;
  late ApiFalsa api;
  late SyncMotor motor;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_motor_');
    db = await factory.openDatabase(
      '${dir.path}/teste.db',
      options: OpenDatabaseOptions(
        version: 64,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );
    api = ApiFalsa();
    motor = SyncMotor(
      db: db,
      api: api,
      identidade: const SyncIdentidadeFixa(uid: uid, token: 'tok'),
    );
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // ------------------------------------------------------------------ apoio

  Future<int> inserirConta([String descricao = 'Itau']) => db.insert(
        'conta_bancaria',
        {'descricao': descricao, 'banco': 'Itau', 'ativa': 1},
      );

  Future<int> inserirCartao([String descricao = 'Nubank']) => db.insert(
        'cartao_credito',
        {'descricao': descricao, 'bandeira': 'Visa', 'ultimos4': '1234'},
      );

  Map<String, Object?> dadosLancamento({
    String descricao = 'Mercado',
    double valor = 50.0,
    String? idConta,
    String? idCartao,
  }) =>
      {
        'valor': valor,
        'descricao': descricao,
        'forma_pagamento': 1,
        'data_hora': 1700000000000,
        'pagamento_fatura': 0,
        'pago': 1,
        'categoria': 3,
        if (idConta != null) 'id_conta': idConta,
        if (idCartao != null) 'id_cartao': idCartao,
      };

  Future<int> inserirLancamento({int? idConta, int? idCartao}) => db.insert(
        'lancamentos',
        {
          'valor': 50.0,
          'descricao': 'Mercado',
          'forma_pagamento': 1,
          'data_hora': 1700000000000,
          'pagamento_fatura': 0,
          'pago': 1,
          'categoria': 3,
          'id_conta': idConta,
          'id_cartao': idCartao,
        },
      );

  Future<String> syncIdDe(String tabela, int id, [String pk = 'id']) async =>
      (await db.query(tabela, where: '$pk = ?', whereArgs: [id]))
          .first[SyncCols.id] as String;

  Future<int> umInt(String sql) async =>
      (await db.rawQuery(sql)).first.values.first as int;

  Future<int> pendentesEm(String tabela) => umInt(
        'SELECT COUNT(*) FROM $tabela WHERE ${SyncCols.pendente} = 1',
      );

  Future<int> contar(String tabela) =>
      umInt('SELECT COUNT(*) FROM $tabela');

  Future<String?> estado(String chave) async {
    final r = await db.query(kSyncEstadoTable,
        columns: ['valor'], where: 'chave = ?', whereArgs: [chave]);
    return r.isEmpty ? null : r.first['valor'] as String?;
  }

  // ------------------------------------------------------------------ subida

  group('subida', () {
    test('sobe o pendente com a FK traduzida e o pai antes do filho', () async {
      final idConta = await inserirConta();
      await inserirLancamento(idConta: idConta);

      final r = await motor.sincronizar();

      expect(r.ok, isTrue, reason: '${r.erro}');
      expect(api.envios, hasLength(1));

      final lote = api.envios.single;
      final tabelas = lote.map((m) => m.tabela).toList();
      expect(tabelas.indexOf('conta_bancaria'),
          lessThan(tabelas.indexOf('lancamentos')));

      final lanc = lote.firstWhere((m) => m.tabela == 'lancamentos');
      // O servidor nunca ve o id INTEGER local.
      expect(lanc.dados['id_conta'], await syncIdDe('conta_bancaria', idConta));
      expect(lanc.dados.containsKey('id'), isFalse);
      expect(lanc.dados['descricao'], 'Mercado');
    });

    test('a fila de saida esvazia e nao se enche de novo', () async {
      await inserirConta();
      await inserirCartao();

      await motor.sincronizar();

      // Este e o teste que importa mais na subida. O gatilho de UPDATE marca
      // `sync_pendente = 1` em qualquer update; limpar a fila de saida sem a
      // guarda a encheria de novo, e o app subiria as mesmas linhas para
      // sempre, a cada sync, de graca.
      expect(await pendentesEm('conta_bancaria'), 0);
      expect(await pendentesEm('cartao_credito'), 0);

      await motor.sincronizar();
      expect(api.envios, hasLength(1), reason: 'nao havia nada novo a subir');
    });

    test('edicao durante o envio continua na fila de saida', () async {
      final id = await inserirConta();

      api.antesDeResponder = (_) async {
        // O usuario renomeia a conta enquanto o lote esta na rede: o gatilho
        // da a ela uma versao nova. Confirmar o envio pela versao antiga
        // apagaria essa edicao da fila, e ela nunca subiria.
        await db.update('conta_bancaria', {'descricao': 'Itau PJ'},
            where: 'id = ?', whereArgs: [id]);
      };

      await motor.sincronizar();

      expect(await pendentesEm('conta_bancaria'), 1);
    });

    test('lapide sobe e sai da tabela de lapides quando aceita', () async {
      final id = await inserirConta();
      await motor.sincronizar();

      await db.delete('conta_bancaria', where: 'id = ?', whereArgs: [id]);
      expect(await contar(kSyncLapidesTable), 1);

      await motor.sincronizar();

      final lapides = api.envios.last.where((m) => m.excluido).toList();
      expect(lapides, hasLength(1));
      expect(lapides.single.tabela, 'conta_bancaria');
      expect(await contar(kSyncLapidesTable), 0);
    });

    test('recusa fica visivel e a linha nao e descartada', () async {
      await inserirConta();

      api.respostasEnvio.add(const EnviarResposta(
        cursor: 1,
        aceitas: 0,
        recusadas: [],
      ));
      // Recusa montada depois de saber o sync_id, no proprio hook.
      api.antesDeResponder = (mudancas) async {
        api.respostasEnvio.insert(
          0,
          EnviarResposta(
            cursor: 1,
            aceitas: 0,
            recusadas: [
              Recusa(
                tabela: mudancas.first.tabela,
                syncId: mudancas.first.syncId,
                motivo: 'tabela fora da lista',
              ),
            ],
          ),
        );
      };

      final r = await motor.sincronizar();

      expect(r.recusadas, hasLength(1));
      expect(r.recusadas.single.motivo, 'tabela fora da lista');
      // Recusa e bug, nao caso de uso. A linha fica pendente para nao
      // desaparecer enquanto o bug nao for consertado.
      expect(await pendentesEm('conta_bancaria'), 1);
    });

    test('linha cujo pai foi apagado aqui nao sobe, e e contada', () async {
      final idCartao = await inserirCartao();
      await inserirLancamento(idCartao: idCartao);
      // Apaga o pai direto, deixando a filha pendurada.
      await db.delete('cartao_credito', where: 'id = ?', whereArgs: [idCartao]);

      final r = await motor.sincronizar();

      expect(r.orfasLocais, 1);
      final subiram = api.envios.expand((e) => e).where((m) => !m.excluido);
      expect(subiram.where((m) => m.tabela == 'lancamentos'), isEmpty);
    });
  });

  // ----------------------------------------------------------------- descida

  group('descida', () {
    test('grava o que baixou traduzindo sync_id para id local', () async {
      const syncConta = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      const syncLanc = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

      api.paginas.add(ReceberResposta(
        cursor: 7,
        temMais: false,
        mudancas: [
          Mudanca(
            tabela: 'conta_bancaria',
            syncId: syncConta,
            versao: 100,
            dados: const {'descricao': 'Nubank Conta', 'ativa': 1},
          ),
          Mudanca(
            tabela: 'lancamentos',
            syncId: syncLanc,
            versao: 101,
            dados: dadosLancamento(idConta: syncConta),
          ),
        ],
      ));

      final r = await motor.sincronizar();

      expect(r.baixou, 2);
      final conta = (await db.query('conta_bancaria')).single;
      final lanc = (await db.query('lancamentos')).single;

      expect(lanc['id_conta'], conta['id']);
      expect(lanc[SyncCols.id], syncLanc);
      expect(lanc[SyncCols.usuarioId], uid);
      expect(await estado(kSyncCursorChave), '7');
    });

    test('o que baixou nao volta a subir', () async {
      api.paginas.add(const ReceberResposta(
        cursor: 3,
        temMais: false,
        mudancas: [
          Mudanca(
            tabela: 'conta_bancaria',
            syncId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
            versao: 50,
            dados: {'descricao': 'Do servidor', 'ativa': 1},
          ),
        ],
      ));

      await motor.sincronizar();

      // Sem a guarda, gravar esta linha a marcaria como pendente e ela
      // subiria de volta ao servidor que acabou de manda-la: pingue-pongue
      // sem fim, de graca, no plano de dados do usuario.
      expect(await pendentesEm('conta_bancaria'), 0);

      // O primeiro sync subiu as categorias que a migration semeia na
      // instalacao; o que importa aqui e que a segunda rodada nao suba nada.
      final enviosAntes = api.envios.length;
      await motor.sincronizar();
      expect(api.envios.length, enviosAntes);
    });

    test('exclusao do servidor apaga aqui e nao gera lapide nova', () async {
      final id = await inserirConta();
      await motor.sincronizar();
      final syncId = await syncIdDe('conta_bancaria', id);

      api.paginas.add(ReceberResposta(
        cursor: 9,
        temMais: false,
        mudancas: [
          Mudanca(
            tabela: 'conta_bancaria',
            syncId: syncId,
            versao: DateTime.now().millisecondsSinceEpoch + 1000,
            excluido: true,
          ),
        ],
      ));

      await motor.sincronizar();

      expect(await contar('conta_bancaria'), 0);
      // A lapide local faria a exclusao voltar ao servidor como se fosse
      // decisao deste aparelho.
      expect(await contar(kSyncLapidesTable), 0);
    });

    test('versao mais antiga do servidor nao sobrescreve a nossa', () async {
      final id = await inserirConta('Nome local');
      final syncId = await syncIdDe('conta_bancaria', id);

      api.paginas.add(ReceberResposta(
        cursor: 2,
        temMais: false,
        mudancas: [
          Mudanca(
            tabela: 'conta_bancaria',
            syncId: syncId,
            versao: 1, // epoch 1 ms: muito mais antiga que a nossa
            dados: const {'descricao': 'Nome velho', 'ativa': 1},
          ),
        ],
      ));

      await motor.sincronizar();

      final conta = (await db.query('conta_bancaria')).single;
      expect(conta['descricao'], 'Nome local');
    });
  });

  // ---------------------------------------------------------- fila de entrada

  group('fila de entrada', () {
    const syncConta = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
    const syncLanc = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';

    test('filho sem pai espera na fila em vez de entrar com FK nula', () async {
      api.paginas.add(ReceberResposta(
        cursor: 4,
        temMais: false,
        mudancas: [
          Mudanca(
            tabela: 'lancamentos',
            syncId: syncLanc,
            versao: 200,
            dados: dadosLancamento(idConta: syncConta),
          ),
        ],
      ));

      final r = await motor.sincronizar();

      // FK nula aqui seria lancamento sem conta: um valor que nao aparece em
      // relatorio nenhum e que ninguem percebe que esta faltando.
      expect(await contar('lancamentos'), 0);
      expect(r.naFila, 1);

      final espera = (await motor.pendenciasDaFila()).single;
      expect(espera['tabela'], 'lancamentos');
      expect(espera['falta'], contains('id_conta'));
      expect(espera['falta'], contains(syncConta));
    });

    test('a fila sobrevive a fechar o app, porque o cursor avancou', () async {
      api.paginas.add(ReceberResposta(
        cursor: 4,
        temMais: false,
        mudancas: [
          Mudanca(
            tabela: 'lancamentos',
            syncId: syncLanc,
            versao: 200,
            dados: dadosLancamento(idConta: syncConta),
          ),
        ],
      ));

      await motor.sincronizar();

      // O cursor avancou com a linha ainda na fila: o servidor nunca vai
      // manda-la de novo, e a fila passa a ser a unica copia dela. Por isso
      // ela e uma tabela, nao uma lista em memoria.
      expect(await estado(kSyncCursorChave), '4');
      expect(await contar(kSyncFilaEntradaTable), 1);
    });

    test('quando o pai chega numa pagina seguinte, a fila drena', () async {
      api.paginas.addAll([
        ReceberResposta(
          cursor: 4,
          temMais: true,
          mudancas: [
            Mudanca(
              tabela: 'lancamentos',
              syncId: syncLanc,
              versao: 200,
              dados: dadosLancamento(idConta: syncConta, descricao: 'Esperando'),
            ),
          ],
        ),
        const ReceberResposta(
          cursor: 5,
          temMais: false,
          mudancas: [
            Mudanca(
              tabela: 'conta_bancaria',
              syncId: syncConta,
              versao: 201,
              dados: {'descricao': 'Chegou depois', 'ativa': 1},
            ),
          ],
        ),
      ]);

      final r = await motor.sincronizar();

      expect(await contar(kSyncFilaEntradaTable), 0);
      final lanc = (await db.query('lancamentos')).single;
      final conta = (await db.query('conta_bancaria')).single;
      expect(lanc['descricao'], 'Esperando');
      expect(lanc['id_conta'], conta['id']);
      expect(r.naFila, 0);
      expect(r.baixou, 2);
    });

    test('lapide do pai limpa o filho que esperava por ele', () async {
      api.paginas.addAll([
        ReceberResposta(
          cursor: 4,
          temMais: true,
          mudancas: [
            Mudanca(
              tabela: 'lancamentos',
              syncId: syncLanc,
              versao: 200,
              dados: dadosLancamento(idConta: syncConta),
            ),
          ],
        ),
        const ReceberResposta(
          cursor: 5,
          temMais: false,
          mudancas: [
            Mudanca(
              tabela: 'lancamentos',
              syncId: syncLanc,
              versao: 300,
              excluido: true,
            ),
          ],
        ),
      ]);

      await motor.sincronizar();

      // A linha foi apagada na origem. Nao faz sentido ela seguir esperando
      // um pai que tambem nao vem.
      expect(await contar(kSyncFilaEntradaTable), 0);
      expect(await contar('lancamentos'), 0);
    });
  });

  // ------------------------------------------------------------------ cursor

  group('cursor e paginacao', () {
    test('a segunda pagina e pedida a partir do cursor da primeira', () async {
      api.paginas.addAll([
        const ReceberResposta(
          cursor: 10,
          temMais: true,
          mudancas: [
            Mudanca(
              tabela: 'conta_bancaria',
              syncId: 'f1111111-1111-4111-8111-111111111111',
              versao: 10,
              dados: {'descricao': 'A', 'ativa': 1},
            ),
          ],
        ),
        const ReceberResposta(
          cursor: 20,
          temMais: false,
          mudancas: [
            Mudanca(
              tabela: 'conta_bancaria',
              syncId: 'f2222222-2222-4222-8222-222222222222',
              versao: 20,
              dados: {'descricao': 'B', 'ativa': 1},
            ),
          ],
        ),
      ]);

      await motor.sincronizar();

      expect(api.cursoresPedidos, [0, 10]);
      expect(await estado(kSyncCursorChave), '20');
      expect(await contar('conta_bancaria'), 2);
    });

    test('cursor que nao avanca nao faz a rodada girar para sempre', () async {
      // Um servidor que respondesse `temMais: true` com o mesmo cursor
      // deixaria o app num laco infinito consumindo dados do usuario.
      for (var i = 0; i < 5; i++) {
        api.paginas.add(const ReceberResposta(cursor: 0, temMais: true));
      }

      final r = await motor.sincronizar();

      expect(r.ok, isTrue);
      expect(api.cursoresPedidos.length, lessThan(3));
    });
  });

  // ---------------------------------------------------------------- conflito

  group('conflito', () {
    test('a versao do servidor e aplicada na mesma rodada', () async {
      final id = await inserirConta('Nome daqui');
      final syncId = await syncIdDe('conta_bancaria', id);

      api.respostasEnvio.add(EnviarResposta(
        cursor: 1,
        aceitas: 0,
        conflitos: [
          Mudanca(
            tabela: 'conta_bancaria',
            syncId: syncId,
            versao: DateTime.now().millisecondsSinceEpoch + 60000,
            dados: const {'descricao': 'Nome do servidor', 'ativa': 1},
          ),
        ],
      ));

      final r = await motor.sincronizar();

      // Sem isto o app passaria a rodada inteira mostrando um numero que o
      // servidor ja descartou.
      expect(r.conflitos, 1);
      final conta = (await db.query('conta_bancaria')).single;
      expect(conta['descricao'], 'Nome do servidor');
      expect(conta[SyncCols.pendente], 0);
    });
  });

  // ----------------------------------------------------------------- sessao

  group('sessao', () {
    test('sem ninguem logado nao toca na rede', () async {
      final semLogin = SyncMotor(
        db: db,
        api: api,
        identidade: const SyncIdentidadeFixa(),
      );

      final r = await semLogin.sincronizar();

      expect(r.erro, isA<SyncSemSessao>());
      expect(api.envios, isEmpty);
      expect(api.cursoresPedidos, isEmpty);
    });

    test('banco de outra conta para o sync em vez de misturar', () async {
      await db.insert(
        kSyncEstadoTable,
        {'chave': kSyncDonoChave, 'valor': 'outra-pessoa'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await inserirConta();

      final r = await motor.sincronizar();

      // Subir estas linhas sob o uid novo entregaria os dados de um usuario
      // para o outro.
      expect(r.erro, isA<SyncDonoDiferente>());
      expect(api.envios, isEmpty);
    });

    test('o primeiro sync assume as linhas que nao tinham dono', () async {
      // As linhas que ja existiam no aparelho nasceram sem dono: o banco
      // antigo assumia uma pessoa por aparelho.
      final id = await inserirConta();
      await db.update('conta_bancaria', {SyncCols.usuarioId: null},
          where: 'id = ?', whereArgs: [id]);

      await motor.sincronizar();

      final conta = (await db.query('conta_bancaria')).single;
      expect(conta[SyncCols.usuarioId], uid);
      expect(await estado(kSyncDonoChave), uid);
    });

    test('sem rede devolve erro e nao perde a fila de saida', () async {
      await inserirConta();
      api.falha = const SyncSemRede();

      final r = await motor.sincronizar();

      expect(r.erro, isA<SyncSemRede>());
      // Offline-first: ficar sem rede e o caso normal, nao perda de dado.
      expect(await pendentesEm('conta_bancaria'), 1);
    });
  });
}
