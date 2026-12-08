import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// A v65 saiu num APK e rodou em aparelho de verdade, com o local guardado
/// como texto em `produtos.estabelecimento`. A v66 transforma aquilo em
/// cadastro — e perder esse vínculo significaria o usuário reencontrar o
/// catálogo sem lugar nenhum.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late String caminho;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_v66_');
    caminho = '${dir.path}/teste.db';
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// Abre na v65 (local como texto) e grava um cardápio como o app gravava.
  Future<void> criarBancoV65ComCardapio() async {
    final db = await factory.openDatabase(
      caminho,
      options: OpenDatabaseOptions(
        version: 65,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );

    final agora = DateTime.now().millisecondsSinceEpoch;
    Future<void> inserir(String nome, double preco, String? lugar) {
      return db.insert('produtos', {
        'nome': nome,
        'preco': preco,
        'estabelecimento': lugar,
        'criado_em': agora,
        'atualizado_em': agora,
      });
    }

    await inserir('Caranguejo natural', 35, 'Barraca Mar e Sol');
    await inserir('Camarao alho e oleo', 70, 'Barraca Mar e Sol');
    await inserir('Mussarela', 45, 'Pizzaria do Joao');
    await inserir('Pastel', 9, null);

    await db.close();
  }

  Future<Database> abrirAtual() => factory.openDatabase(
        caminho,
        options: OpenDatabaseOptions(
          version: DatabaseConfig.dbVersion,
          onCreate: (db, v) => MigrationFactory.create(db, v),
          onUpgrade: (db, antiga, nova) =>
              MigrationFactory.upgrade(db, antiga, nova),
        ),
      );

  test('cria um local para cada texto distinto', () async {
    await criarBancoV65ComCardapio();
    final db = await abrirAtual();
    addTearDown(db.close);

    final locais = await db.query('estabelecimentos', orderBy: 'nome');

    expect(
      locais.map((l) => l['nome']),
      ['Barraca Mar e Sol', 'Pizzaria do Joao'],
    );
  });

  test('liga cada produto ao local certo', () async {
    await criarBancoV65ComCardapio();
    final db = await abrirAtual();
    addTearDown(db.close);

    final linhas = await db.rawQuery('''
      SELECT p.nome, e.nome AS local
      FROM produtos p
      LEFT JOIN estabelecimentos e ON e.id = p.id_estabelecimento
      ORDER BY p.nome
    ''');

    expect(
      {for (final l in linhas) l['nome'] as String: l['local']},
      {
        'Camarao alho e oleo': 'Barraca Mar e Sol',
        'Caranguejo natural': 'Barraca Mar e Sol',
        'Mussarela': 'Pizzaria do Joao',
        'Pastel': null,
      },
    );
  });

  test('o local novo nasce com identidade de sync', () async {
    await criarBancoV65ComCardapio();
    final db = await abrirAtual();
    addTearDown(db.close);

    final locais = await db.query('estabelecimentos');

    expect(locais, isNotEmpty);
    for (final local in locais) {
      expect(local['sync_id'], isNotNull, reason: 'local sem sync_id');
      expect(local['sync_pendente'], 1, reason: 'local nao vai subir');
    }
  });

  test('rodar de novo nao duplica local nem desfaz o vinculo', () async {
    await criarBancoV65ComCardapio();

    var db = await abrirAtual();
    final antes = await db.query('estabelecimentos');
    await db.close();

    // Reabrir na mesma versao nao dispara onUpgrade; a idempotencia e
    // conferida chamando a migration direto.
    db = await abrirAtual();
    addTearDown(db.close);
    await MigrationFactory.upgrade(db, 65, DatabaseConfig.dbVersion);

    final depois = await db.query('estabelecimentos');
    expect(depois, hasLength(antes.length));

    final semLocal = await db.rawQuery(
      "SELECT COUNT(*) AS n FROM produtos "
      "WHERE id_estabelecimento IS NULL AND estabelecimento IS NOT NULL",
    );
    expect(semLocal.first['n'], 0);
  });
}
