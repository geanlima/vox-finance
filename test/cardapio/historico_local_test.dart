import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';
import 'package:vox_finance/ui/data/modules/produtos/estabelecimento_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/produto_repository.dart';

/// Contar produtos e mesas do mesmo local em um JOIN só multiplicaria as
/// linhas entre si, e os dois números sairiam errados sem reclamar. Este teste
/// existe para pegar isso.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_hist_');
    db = await factory.openDatabase(
      '${dir.path}/teste.db',
      options: OpenDatabaseOptions(
        version: DatabaseConfig.dbVersion,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<int> local(String nome) => db.insert('estabelecimentos', {
    'nome': nome,
    'criado_em': 0,
    'atualizado_em': 0,
  });

  Future<void> produto(int idLocal, String nome) => db.insert('produtos', {
    'nome': nome,
    'preco': 10.0,
    'id_estabelecimento': idLocal,
    'criado_em': 0,
    'atualizado_em': 0,
  });

  Future<void> mesa(
    int idLocal, {
    double? pago,
    int fechadoEm = 0,
  }) => db.insert('mesas', {
    'nome': 'Mesa',
    'id_estabelecimento': idLocal,
    'pessoas': 1,
    'taxa_servico': 0,
    'aberta': pago == null ? 1 : 0,
    'valor_pago': pago,
    'criado_em': 1000,
    'atualizado_em': 1000,
    'fechado_em': pago == null ? null : fechadoEm,
  });

  test('local sem nada vem zerado, e nao fica de fora da lista', () async {
    await local('Barraca Mar e Sol');

    final lista = await lerLocaisComContagem(db);

    expect(lista, hasLength(1));
    expect(lista.first.produtos, 0);
    expect(lista.first.mesas, 0);
    expect(lista.first.totalPago, 0);
    expect(lista.first.ultimaVisita, isNull);
    expect(lista.first.temHistorico, isFalse);
  });

  test('produtos e mesas nao se multiplicam entre si', () async {
    final id = await local('Barraca');
    for (final nome in ['Cerveja', 'Camarao', 'Peixe']) {
      await produto(id, nome);
    }
    await mesa(id, pago: 50);
    await mesa(id, pago: 30);

    final lista = await lerLocaisComContagem(db);

    expect(lista.first.produtos, 3);
    expect(lista.first.mesas, 2);
    expect(lista.first.totalPago, 80);
  });

  test('mesa aberta conta como visita, mas nao soma valor pago', () async {
    final id = await local('Barraca');
    await mesa(id, pago: 40);
    await mesa(id);

    final lista = await lerLocaisComContagem(db);

    expect(lista.first.mesas, 2);
    expect(lista.first.totalPago, 40);
  });

  test('a ultima visita e a mais recente', () async {
    final id = await local('Barraca');
    await mesa(id, pago: 10, fechadoEm: 5000);
    await mesa(id, pago: 10, fechadoEm: 9000);

    final lista = await lerLocaisComContagem(db);

    expect(
      lista.first.ultimaVisita,
      DateTime.fromMillisecondsSinceEpoch(9000),
    );
  });

  test('mesa sem local nao entra na conta de ninguem', () async {
    final id = await local('Barraca');
    await db.insert('mesas', {
      'nome': 'Solta',
      'pessoas': 1,
      'taxa_servico': 0,
      'aberta': 0,
      'valor_pago': 999.0,
      'criado_em': 0,
      'atualizado_em': 0,
      'fechado_em': 0,
    });

    final lista = await lerLocaisComContagem(db);

    expect(lista, hasLength(1));
    expect(lista.first.local.id, id);
    expect(lista.first.mesas, 0);
    expect(lista.first.totalPago, 0);
  });

  group('produtos sem local', () {
    test('conta zero quando todos tem lugar', () async {
      final id = await local('Barraca');
      await produto(id, 'Cerveja');

      expect(await contarProdutosSemLocal(db), 0);
    });

    test('conta os que ficaram soltos', () async {
      final id = await local('Barraca');
      await produto(id, 'Cerveja');
      await db.insert('produtos', {
        'nome': 'Solto',
        'preco': 5.0,
        'criado_em': 0,
        'atualizado_em': 0,
      });

      expect(await contarProdutosSemLocal(db), 1);
    });

    test('apagar o local joga os produtos dele para os soltos', () async {
      final id = await local('Barraca');
      await produto(id, 'Cerveja');
      await produto(id, 'Camarao');

      await apagarLocalSoltandoVinculos(db, id);

      expect(await contarProdutosSemLocal(db), 2);
    });
  });

  group('apagar o local', () {
    test('solta produtos e mesas, sem apagar nenhum dos dois', () async {
      final id = await local('Barraca');
      await produto(id, 'Cerveja');
      await mesa(id, pago: 50);

      await apagarLocalSoltandoVinculos(db, id);

      expect(await db.query('estabelecimentos'), isEmpty);

      final produtos = await db.query('produtos');
      expect(produtos, hasLength(1));
      expect(produtos.first['id_estabelecimento'], isNull);

      final mesas = await db.query('mesas');
      expect(mesas, hasLength(1));
      expect(mesas.first['id_estabelecimento'], isNull);
      expect(mesas.first['valor_pago'], 50);
    });

    test('nao encosta no que e de outro local', () async {
      final a = await local('A');
      final b = await local('B');
      await produto(b, 'Peixe');
      await mesa(b, pago: 20);

      await apagarLocalSoltandoVinculos(db, a);

      final lista = await lerLocaisComContagem(db);
      expect(lista, hasLength(1));
      expect(lista.first.local.nome, 'B');
      expect(lista.first.produtos, 1);
      expect(lista.first.mesas, 1);
    });
  });

  test('cada local fica com o historico dele', () async {
    final a = await local('A barraca');
    final b = await local('B restaurante');
    await produto(a, 'Cerveja');
    await mesa(a, pago: 20);
    await mesa(b, pago: 100);
    await mesa(b, pago: 50);

    final lista = await lerLocaisComContagem(db);

    expect(lista.map((e) => e.local.nome), ['A barraca', 'B restaurante']);
    expect(lista[0].mesas, 1);
    expect(lista[0].totalPago, 20);
    expect(lista[1].mesas, 2);
    expect(lista[1].totalPago, 150);
  });
}
