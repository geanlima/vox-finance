import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/sync/sync_registry.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// Os gatilhos sao o que permite sincronizar sem reescrever as ~689 chamadas
/// SQL do app. Se eles falharem, o app continua funcionando e o sync para de
/// ver as alteracoes -- falha silenciosa, a pior especie. Daí estes testes.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_trg_');
    db = await factory.openDatabase(
      '${dir.path}/teste.db',
      options: OpenDatabaseOptions(
        version: 63,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<int> inserirCartao([String descricao = 'Nubank']) => db.insert(
        'cartao_credito',
        {'descricao': descricao, 'bandeira': 'Mastercard', 'ultimos4': '1234'},
      );

  Future<Map<String, Object?>> lerCartao(int id) async =>
      (await db.query('cartao_credito', where: 'id = ?', whereArgs: [id])).first;

  Future<void> ligarModoAplicando() => db.insert(
        kSyncEstadoTable,
        {'chave': kSyncAplicandoChave, 'valor': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> desligarModoAplicando() => db.delete(
        kSyncEstadoTable,
        where: 'chave = ?',
        whereArgs: [kSyncAplicandoChave],
      );

  group('escrita normal do app', () {
    test('INSERT ganha identidade, versao e entra na fila de saida', () async {
      final id = await inserirCartao();
      final linha = await lerCartao(id);

      expect(linha[SyncCols.id], isNotNull);
      expect(linha[SyncCols.id], hasLength(36));
      expect(linha[SyncCols.pendente], 1);
      expect(linha[SyncCols.versao] as int, greaterThan(0));
    });

    test('INSERT respeita um sync_id que o proprio sync ja definiu', () async {
      const meu = '11111111-1111-4111-8111-111111111111';
      final id = await db.insert('cartao_credito', {
        'descricao': 'Vindo do servidor',
        'bandeira': 'Visa',
        'ultimos4': '9999',
        SyncCols.id: meu,
      });

      expect((await lerCartao(id))[SyncCols.id], meu);
    });

    test('INSERT carimba o dono que esta logado no aparelho', () async {
      await db.insert(
        kSyncEstadoTable,
        {'chave': kSyncDonoChave, 'valor': 'uid-firebase-abc'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      final id = await inserirCartao();
      expect((await lerCartao(id))[SyncCols.usuarioId], 'uid-firebase-abc');
    });

    test('UPDATE sobe a versao e devolve a linha para a fila', () async {
      final id = await inserirCartao();

      // Simula o estado depois de um sync bem-sucedido.
      await db.rawUpdate(
        'UPDATE cartao_credito SET ${SyncCols.pendente} = 0 WHERE id = ?',
        [id],
      );
      // O proprio UPDATE acima dispara o gatilho, que remarca como pendente --
      // comportamento correto: foi uma escrita local. Zeramos sem gatilho:
      await ligarModoAplicando();
      await db.rawUpdate(
        'UPDATE cartao_credito SET ${SyncCols.pendente} = 0, '
        '${SyncCols.versao} = 1000 WHERE id = ?',
        [id],
      );
      await desligarModoAplicando();

      expect((await lerCartao(id))[SyncCols.pendente], 0);

      await db.update(
        'cartao_credito',
        {'descricao': 'Nubank Ultravioleta'},
        where: 'id = ?',
        whereArgs: [id],
      );

      final depois = await lerCartao(id);
      expect(depois['descricao'], 'Nubank Ultravioleta');
      expect(depois[SyncCols.pendente], 1);
      expect(depois[SyncCols.versao] as int, greaterThan(1000));
    });

    test('DELETE fisico deixa lapide para a exclusao poder viajar', () async {
      final id = await inserirCartao();
      final syncId = (await lerCartao(id))[SyncCols.id] as String;

      // Exatamente como o app apaga hoje, sem exclusao logica.
      await db.delete('cartao_credito', where: 'id = ?', whereArgs: [id]);

      final lapides = await db.query(kSyncLapidesTable);
      expect(lapides, hasLength(1));
      expect(lapides.first['tabela'], 'cartao_credito');
      expect(lapides.first['sync_id'], syncId);
      expect(lapides.first['versao'] as int, greaterThan(0));
    });

    test('duas edicoes seguidas geram versoes diferentes', () async {
      // Se a versao tivesse resolucao de segundos, estas duas empatariam e o
      // servidor nao saberia qual e a mais nova.
      final id = await inserirCartao();
      final v1 = (await lerCartao(id))[SyncCols.versao] as int;

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await db.update('cartao_credito', {'descricao': 'B'},
          where: 'id = ?', whereArgs: [id]);
      final v2 = (await lerCartao(id))[SyncCols.versao] as int;

      expect(v2, greaterThan(v1));
    });
  });

  group('modo aplicando (o sync escrevendo o que baixou)', () {
    test('INSERT nao entra na fila de saida', () async {
      await ligarModoAplicando();

      final id = await db.insert('cartao_credito', {
        'descricao': 'Do servidor',
        'bandeira': 'Elo',
        'ultimos4': '4321',
        SyncCols.id: '22222222-2222-4222-8222-222222222222',
        SyncCols.versao: 5000,
        SyncCols.pendente: 0,
      });

      await desligarModoAplicando();

      final linha = await lerCartao(id);
      // Sem a guarda, isto viria 1 e a linha subiria de volta ao servidor
      // que acabou de manda-la: pingue-pongue sem fim.
      expect(linha[SyncCols.pendente], 0);
      expect(linha[SyncCols.versao], 5000);
    });

    test('UPDATE nao sobe a versao nem remarca como pendente', () async {
      final id = await inserirCartao();

      await ligarModoAplicando();
      await db.update(
        'cartao_credito',
        {'descricao': 'Nome do servidor', SyncCols.versao: 7000,
         SyncCols.pendente: 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      await desligarModoAplicando();

      final linha = await lerCartao(id);
      expect(linha['descricao'], 'Nome do servidor');
      expect(linha[SyncCols.versao], 7000);
      expect(linha[SyncCols.pendente], 0);
    });

    test('DELETE nao deixa lapide', () async {
      final id = await inserirCartao();

      await ligarModoAplicando();
      await db.delete('cartao_credito', where: 'id = ?', whereArgs: [id]);
      await desligarModoAplicando();

      // A exclusao veio do servidor; anotar lapide a devolveria para la.
      expect(await db.query(kSyncLapidesTable), isEmpty);
    });
  });

  group('cobertura', () {
    test('toda tabela do registro tem os tres gatilhos', () async {
      // Banco proprio na versao atual do schema: as tabelas do registro nao
      // nasceram todas na v63 (`produtos` e `consumo_itens` chegaram na v65),
      // e a v63 pula de proposito tabela que ainda nao existe. A garantia que
      // interessa e sobre o banco de hoje.
      final atual = await factory.openDatabase(
        '${dir.path}/atual.db',
        options: OpenDatabaseOptions(
          version: DatabaseConfig.dbVersion,
          onCreate: (db, v) => MigrationFactory.create(db, v),
        ),
      );
      addTearDown(atual.close);

      final nomes = (await atual.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'trigger'",
      )).map((r) => r['name'] as String).toSet();

      for (final tabela in kSyncTables) {
        for (final sufixo in ['ins', 'upd', 'del']) {
          expect(
            nomes,
            contains('trg_${tabela.nome}_sync_$sufixo'),
            reason: 'falta o gatilho $sufixo em ${tabela.nome}',
          );
        }
      }
    });

    test('lancamentos tambem sao capturados, nao so os cadastros', () async {
      final idLancamento = await db.insert('lancamentos', {
        'valor': 42.5,
        'descricao': 'Mercado',
        'forma_pagamento': 1,
        'data_hora': DateTime.now().millisecondsSinceEpoch,
        'pagamento_fatura': 0,
        'pago': 1,
        'categoria': 1,
        'tipo_movimento': 1,
        'tipo_despesa': 2,
      });

      final linha = (await db.query('lancamentos',
              where: 'id = ?', whereArgs: [idLancamento]))
          .first;

      expect(linha[SyncCols.id], isNotNull);
      expect(linha[SyncCols.pendente], 1);
    });
  });
}
