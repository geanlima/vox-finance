import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/sync/sync_registry.dart';
import 'package:vox_finance/sync/tradutor_fk.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// A traducao de FK e o lugar do sync onde o erro **nao da erro**: um
/// `id_cartao` traduzido para o numero errado aponta para outro cartao que
/// existe, e o app mostra a despesa no cartao errado sem reclamar de nada.
/// Por isso estes testes sao detalhados.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;
  late TradutorFk tradutor;

  final tabelaLancamentos = kSyncTabelasPorNome['lancamentos']!;
  final tabelaCdi = kSyncTabelasPorNome['investimento_cdi_config']!;
  final tabelaCartao = kSyncTabelasPorNome['cartao_credito']!;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_trad_');
    db = await factory.openDatabase(
      '${dir.path}/teste.db',
      options: OpenDatabaseOptions(
        version: 64,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );
    tradutor = TradutorFk(db);
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<int> inserirCartao([String descricao = 'Nubank']) => db.insert(
        'cartao_credito',
        {'descricao': descricao, 'bandeira': 'Visa', 'ultimos4': '1234'},
      );

  Future<int> inserirConta([String descricao = 'Itau']) => db.insert(
        'conta_bancaria',
        {'descricao': descricao, 'banco': 'Itau', 'ativa': 1},
      );

  Future<int> inserirLancamento({int? idCartao, int? idConta}) => db.insert(
        'lancamentos',
        {
          'valor': 99.9,
          'descricao': 'Mercado',
          'forma_pagamento': 1,
          'data_hora': DateTime.now().millisecondsSinceEpoch,
          'pagamento_fatura': 0,
          'pago': 1,
          'categoria': 3,
          'id_cartao': idCartao,
          'id_conta': idConta,
        },
      );

  Future<Map<String, Object?>> ler(String tabela, String pk, int id) async =>
      (await db.query(tabela, where: '$pk = ?', whereArgs: [id])).first;

  Future<String> syncIdDe(String tabela, String pk, int id) async =>
      (await ler(tabela, pk, id))[SyncCols.id] as String;

  group('subida: id local -> sync_id', () {
    test('troca a FK pelo sync_id da linha pai', () async {
      final idCartao = await inserirCartao();
      final idLanc = await inserirLancamento(idCartao: idCartao);

      final r = await tradutor.paraRede(
        tabelaLancamentos,
        await ler('lancamentos', 'id', idLanc),
      );

      expect(r, isA<TraducaoPronta>());
      final dados = (r as TraducaoPronta).dados;
      expect(dados['id_cartao'], await syncIdDe('cartao_credito', 'id', idCartao));
      expect(dados['descricao'], 'Mercado');
      expect(dados['valor'], 99.9);
    });

    test('a PK local nao viaja', () async {
      final idLanc = await inserirLancamento();
      final r = await tradutor.paraRede(
        tabelaLancamentos,
        await ler('lancamentos', 'id', idLanc),
      ) as TraducaoPronta;

      // `lancamentos.id = 1` e um lancamento diferente em cada aparelho.
      expect(r.dados.containsKey('id'), isFalse);
    });

    test('as colunas do motor de sync nao viajam no payload', () async {
      final idLanc = await inserirLancamento();
      final r = await tradutor.paraRede(
        tabelaLancamentos,
        await ler('lancamentos', 'id', idLanc),
      ) as TraducaoPronta;

      for (final coluna in SyncCols.todas) {
        expect(r.dados.containsKey(coluna), isFalse, reason: coluna);
      }
    });

    test('coluna que e so deste aparelho fica em casa', () async {
      final id = await inserirCartao();
      await db.update(
        'cartao_credito',
        {'foto_path': '/data/user/0/app/files/foto.png'},
        where: 'id = ?',
        whereArgs: [id],
      );

      final r = await tradutor.paraRede(
        tabelaCartao,
        await ler('cartao_credito', 'id', id),
      ) as TraducaoPronta;

      // O caminho do arquivo nao existe no outro aparelho; subir seria mandar
      // um ponteiro para o vazio.
      expect(tabelaCartao.colunasLocais, contains('foto_path'));
      expect(r.dados.containsKey('foto_path'), isFalse);
    });

    test('FK nula continua nula, nao vira falta de pai', () async {
      final idLanc = await inserirLancamento();
      final r = await tradutor.paraRede(
        tabelaLancamentos,
        await ler('lancamentos', 'id', idLanc),
      ) as TraducaoPronta;

      expect(r.dados['id_cartao'], isNull);
      expect(r.dados['id_conta'], isNull);
    });

    test('pai apagado aqui devolve falta de pai, nao FK anulada', () async {
      final idCartao = await inserirCartao();
      final idLanc = await inserirLancamento(idCartao: idCartao);

      // Apaga o pai direto no banco, deixando a linha filha pendurada.
      await db.delete('cartao_credito', where: 'id = ?', whereArgs: [idCartao]);

      final r = await tradutor.paraRede(
        tabelaLancamentos,
        await ler('lancamentos', 'id', idLanc),
      );

      expect(r, isA<TraducaoFaltaPai>());
      final falta = r as TraducaoFaltaPai;
      expect(falta.coluna, 'id_cartao');
      expect(falta.tabelaPai, 'cartao_credito');
      expect(falta.referencia, idCartao);
    });

    test('quando a PK e a propria FK, ela viaja traduzida', () async {
      final idCarteira = await db.insert(
        'investimento_carteiras',
        {'nome': 'CDI', 'criado_em': 1},
      );
      await db.insert('investimento_cdi_config', {
        'id_carteira': idCarteira,
        'criado_em': 1,
      });

      final r = await tradutor.paraRede(
        tabelaCdi,
        await ler('investimento_cdi_config', 'id_carteira', idCarteira),
      ) as TraducaoPronta;

      // `id_carteira INTEGER PRIMARY KEY`: e PK e FK ao mesmo tempo. Como PK
      // seria removida; como FK precisa subir traduzida, senao a linha chega
      // no outro aparelho sem dizer de que carteira ela e.
      expect(tabelaCdi.pk, 'id_carteira');
      expect(
        r.dados['id_carteira'],
        await syncIdDe('investimento_carteiras', 'id', idCarteira),
      );
    });

    test('valor que nao atravessa JSON falha nomeando a coluna', () async {
      final id = await inserirCartao();
      final linha = Map<String, Object?>.from(
        await ler('cartao_credito', 'id', id),
      )..['descricao'] = Uint8List.fromList([1, 2, 3]);

      // Nenhuma tabela do sync tem BLOB hoje. Se um dia tiver, e melhor
      // estourar dizendo qual coluna do que subir bytes que a descida nao
      // sabe desfazer.
      expect(
        () => tradutor.paraRede(tabelaCartao, linha),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('descida: sync_id -> id local', () {
    test('troca o sync_id do pai pelo id local', () async {
      final idConta = await inserirConta();
      final syncConta = await syncIdDe('conta_bancaria', 'id', idConta);

      final r = await tradutor.paraLocal(
        tabelaLancamentos,
        {
          'valor': 10.0,
          'descricao': 'Padaria',
          'forma_pagamento': 1,
          'data_hora': 1,
          'pagamento_fatura': 0,
          'pago': 1,
          'categoria': 2,
          'id_conta': syncConta,
        },
        colunasExistentes: await _colunas(db, 'lancamentos'),
      ) as TraducaoPronta;

      expect(r.dados['id_conta'], idConta);
    });

    test('pai que ainda nao chegou devolve falta de pai', () async {
      const inexistente = '00000000-0000-4000-8000-000000000000';

      final r = await tradutor.paraLocal(
        tabelaLancamentos,
        {'descricao': 'Orfa', 'id_conta': inexistente},
        colunasExistentes: await _colunas(db, 'lancamentos'),
      );

      expect(r, isA<TraducaoFaltaPai>());
      expect((r as TraducaoFaltaPai).referencia, inexistente);
    });

    test('coluna que este app ainda nao tem e descartada, nao derruba a linha',
        () async {
      final r = await tradutor.paraLocal(
        tabelaCartao,
        {'descricao': 'Novo', 'coluna_do_futuro': 'xyz'},
        colunasExistentes: await _colunas(db, 'cartao_credito'),
      ) as TraducaoPronta;

      // Um aparelho com versao mais nova do app pode mandar coluna que este
      // nao conhece. Descartar perde aquela coluna; falhar perderia a linha
      // inteira, que e pior.
      expect(r.dados.containsKey('coluna_do_futuro'), isFalse);
      expect(r.dados['descricao'], 'Novo');
    });
  });

  group('cache', () {
    test('acerto e memorizado', () async {
      final id = await inserirCartao();
      final esperado = await syncIdDe('cartao_credito', 'id', id);

      expect(await tradutor.syncIdDe('cartao_credito', id), esperado);

      // Apaga a linha: se o cache nao tivesse guardado, isto devolveria null.
      await db.delete('cartao_credito', where: 'id = ?', whereArgs: [id]);
      expect(await tradutor.syncIdDe('cartao_credito', id), esperado);
    });

    test('nao-achei nunca e memorizado', () async {
      // Chave do comportamento: o pai pode chegar mais adiante na mesma
      // rodada de sync. Se o miss ficasse no cache, o filho que vem depois
      // dele na mesma pagina iria para a fila de entrada sem motivo.
      const syncId = '11111111-1111-4111-8111-111111111111';
      expect(await tradutor.idLocalDe('cartao_credito', syncId), isNull);

      final id = await db.insert('cartao_credito', {
        'descricao': 'Chegou depois',
        'bandeira': 'Visa',
        'ultimos4': '0000',
        SyncCols.id: syncId,
      });

      expect(await tradutor.idLocalDe('cartao_credito', syncId), id);
    });

    test('esquecer limpa a tabela inteira', () async {
      final id = await inserirCartao();
      await tradutor.syncIdDe('cartao_credito', id);
      tradutor.esquecer('cartao_credito');

      await db.delete('cartao_credito', where: 'id = ?', whereArgs: [id]);
      expect(await tradutor.syncIdDe('cartao_credito', id), isNull);
    });
  });
}

Future<Set<String>> _colunas(Database db, String tabela) async {
  final info = await db.rawQuery('PRAGMA table_info($tabela);');
  return info.map((c) => c['name'] as String).toSet();
}
