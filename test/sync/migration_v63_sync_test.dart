import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/sync/sync_registry.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';
import 'package:vox_finance/ui/data/migrations/migration_v63_sync.dart';

/// A migration v63 e a fundacao do sync: se ela errar, erra em cima de dados
/// financeiros que ja existem no aparelho da pessoa. Por isso o teste exercita
/// o caminho real -- banco na versao 62 **com dados**, depois upgrade.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late String caminho;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_v63_');
    caminho = '${dir.path}/teste.db';
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// Abre o banco na versao 62 (antes do sync) e insere dados de verdade.
  Future<void> criarBancoV62ComDados() async {
    final db = await factory.openDatabase(
      caminho,
      options: OpenDatabaseOptions(
        version: 62,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );

    final idCartao = await db.insert('cartao_credito', {
      'descricao': 'Nubank',
      'bandeira': 'Mastercard',
      'ultimos4': '1234',
    });
    final idConta = await db.insert('conta_bancaria', {
      'descricao': 'Conta corrente',
      'ativa': 1,
    });

    for (var i = 1; i <= 3; i++) {
      await db.insert('lancamentos', {
        'valor': 10.0 * i,
        'descricao': 'Compra $i',
        'forma_pagamento': 1,
        'data_hora': DateTime.now().millisecondsSinceEpoch,
        'pagamento_fatura': 0,
        'pago': 1,
        'categoria': 1,
        'id_cartao': idCartao,
        'id_conta': idConta,
        'tipo_movimento': 1,
        'tipo_despesa': 2,
      });
    }

    await db.close();
  }

  /// Reabre na versao 63, disparando o onUpgrade de verdade.
  Future<Database> abrirV63() => factory.openDatabase(
        caminho,
        options: OpenDatabaseOptions(
          version: 63,
          onCreate: (db, v) => MigrationFactory.create(db, v),
          onUpgrade: (db, antiga, nova) =>
              MigrationFactory.upgrade(db, antiga, nova),
        ),
      );

  /// Reabre na versao atual do schema.
  ///
  /// As tabelas do registro nao nasceram todas na v63 -- `produtos` e
  /// `consumo_itens` chegaram na v65. Conferir a cobertura do registro num
  /// banco parado na 63 cobraria coluna de tabela que ainda nao existe, e a
  /// v63 (de proposito) pula tabela ausente. O que o sync precisa garantir e
  /// que **no banco de hoje** nenhuma tabela do registro ficou de fora.
  Future<Database> abrirNaVersaoAtual() => factory.openDatabase(
        caminho,
        options: OpenDatabaseOptions(
          version: DatabaseConfig.dbVersion,
          onCreate: (db, v) => MigrationFactory.create(db, v),
          onUpgrade: (db, antiga, nova) =>
              MigrationFactory.upgrade(db, antiga, nova),
        ),
      );

  Future<Set<String>> colunasDe(Database db, String tabela) async {
    final info = await db.rawQuery('PRAGMA table_info($tabela);');
    return info.map((c) => c['name'] as String).toSet();
  }

  group('cobertura do registro no banco atual', () {
    test('cria as cinco colunas de sync em todas as tabelas do registro',
        () async {
      await criarBancoV62ComDados();
      final db = await abrirNaVersaoAtual();
      addTearDown(db.close);

      for (final tabela in kSyncTables) {
        final colunas = await colunasDe(db, tabela.nome);
        for (final esperada in SyncCols.todas) {
          expect(
            colunas,
            contains(esperada),
            reason: '$esperada faltando em ${tabela.nome}',
          );
        }
      }
    });
  });

  group('upgrade de 62 para 63', () {

    test('gera um UUID valido e unico para cada linha que ja existia',
        () async {
      await criarBancoV62ComDados();
      final db = await abrirV63();
      addTearDown(db.close);

      final linhas = await db.query(
        'lancamentos',
        columns: ['id', SyncCols.id, SyncCols.versao, SyncCols.pendente],
        orderBy: 'id',
      );

      expect(linhas, hasLength(3));

      final uuidV4 = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      final vistos = <String>{};

      for (final linha in linhas) {
        final syncId = linha[SyncCols.id] as String?;
        expect(syncId, isNotNull);
        expect(uuidV4.hasMatch(syncId!), isTrue, reason: 'formato: $syncId');
        expect(vistos.add(syncId), isTrue, reason: 'UUID repetido: $syncId');

        // Tudo o que ja estava no aparelho precisa subir no primeiro sync.
        expect(linha[SyncCols.pendente], 1);
        expect(linha[SyncCols.versao], greaterThan(0));
      }
    });

    test('preserva os ids inteiros e as FKs locais', () async {
      await criarBancoV62ComDados();
      final db = await abrirV63();
      addTearDown(db.close);

      // O ponto central da v63: o id INTEGER continua valendo, senao as 47
      // FKs do app quebrariam todas de uma vez.
      final ligados = await db.rawQuery('''
        SELECT l.id, l.descricao, c.descricao AS cartao, b.descricao AS conta
        FROM lancamentos l
        JOIN cartao_credito c ON c.id = l.id_cartao
        JOIN conta_bancaria b ON b.id = l.id_conta
        ORDER BY l.id
      ''');

      expect(ligados, hasLength(3));
      expect(ligados.first['cartao'], 'Nubank');
      expect(ligados.first['conta'], 'Conta corrente');
      expect(ligados.map((r) => r['id']), [1, 2, 3]);
    });

    test('cria a tabela de estado do sync', () async {
      await criarBancoV62ComDados();
      final db = await abrirV63();
      addTearDown(db.close);

      final t = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        [kSyncEstadoTable],
      );
      expect(t, hasLength(1));
    });

    test('o indice de sync_id recusa identidade duplicada', () async {
      await criarBancoV62ComDados();
      final db = await abrirV63();
      addTearDown(db.close);

      final existente = (await db.query(
        'lancamentos',
        columns: [SyncCols.id],
        limit: 1,
      )).first[SyncCols.id] as String;

      expect(
        () => db.insert('lancamentos', {
          'valor': 1.0,
          'descricao': 'Clone',
          'forma_pagamento': 1,
          'data_hora': 0,
          'pagamento_fatura': 0,
          'pago': 0,
          'categoria': 1,
          'tipo_movimento': 1,
          'tipo_despesa': 2,
          SyncCols.id: existente,
        }),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('idempotencia', () {
    test('aplicar duas vezes nao erra nem troca os UUIDs ja gerados', () async {
      await criarBancoV62ComDados();
      final db = await abrirV63();
      addTearDown(db.close);

      final antes = await db.query(
        'lancamentos',
        columns: ['id', SyncCols.id],
        orderBy: 'id',
      );

      await MigrationV63Sync.aplicar(db);
      await MigrationV63Sync.aplicar(db);

      final depois = await db.query(
        'lancamentos',
        columns: ['id', SyncCols.id],
        orderBy: 'id',
      );

      expect(depois, equals(antes));
    });
  });

  group('banco novo direto na 63', () {
    test('ja nasce com as colunas de sync', () async {
      final db = await factory.openDatabase(
        caminho,
        options: OpenDatabaseOptions(
          version: 63,
          onCreate: (db, v) => MigrationFactory.create(db, v),
        ),
      );
      addTearDown(db.close);

      final colunas = await colunasDe(db, 'lancamentos');
      for (final esperada in SyncCols.todas) {
        expect(colunas, contains(esperada));
      }
    });
  });

  group('registro', () {
    test('nao lista a mesma tabela duas vezes', () {
      final nomes = kSyncTables.map((t) => t.nome).toList();
      expect(nomes.toSet(), hasLength(nomes.length));
    });

    test('toda FK aponta para uma tabela que tambem sincroniza', () {
      final nomes = kSyncTables.map((t) => t.nome).toSet();
      for (final tabela in kSyncTables) {
        for (final destino in tabela.fks.values) {
          expect(
            nomes,
            contains(destino),
            reason:
                '${tabela.nome} aponta para $destino, que nao esta no sync -- '
                'a FK nao teria como ser traduzida',
          );
        }
      }
    });

    test('pai sempre vem antes do filho na ordem do registro', () {
      final posicao = <String, int>{};
      for (var i = 0; i < kSyncTables.length; i++) {
        posicao[kSyncTables[i].nome] = i;
      }
      for (final tabela in kSyncTables) {
        for (final destino in tabela.fks.values) {
          expect(
            posicao[destino]!,
            lessThan(posicao[tabela.nome]!),
            reason: '$destino precisa vir antes de ${tabela.nome}',
          );
        }
      }
    });

    test('nenhuma tabela esta no sync e fora dele ao mesmo tempo', () {
      for (final tabela in kSyncTables) {
        expect(kTabelasForaDoSync.keys, isNot(contains(tabela.nome)));
      }
    });
  });
}
