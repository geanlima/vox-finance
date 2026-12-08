import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';
import 'package:vox_finance/ui/data/models/consumo_item.dart';
import 'package:vox_finance/ui/data/modules/produtos/mesa_repository.dart';

/// A mesa só serve se pedir a mesma coisa duas vezes somar na linha que já
/// está lá. Sem isso, a conta de uma noite vira trinta linhas repetidas e
/// ninguém confere nada.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  ConsumoItem item(
    String nome,
    double preco, {
    double qtd = 1,
    int? idProduto,
  }) => ConsumoItem(
    nome: nome,
    precoUnitario: preco,
    quantidade: qtd,
    idProduto: idProduto,
    criadoEm: DateTime(2026, 12, 7),
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_mesa_');
    db = await factory.openDatabase(
      '${dir.path}/teste.db',
      options: OpenDatabaseOptions(
        version: DatabaseConfig.dbVersion,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );

    await db.insert('mesas', {
      'nome': 'Barraca Mar e Sol',
      'pessoas': 1,
      'taxa_servico': 0,
      'aberta': 1,
      'criado_em': 0,
      'atualizado_em': 0,
    });
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<List<Map<String, Object?>>> itensDaMesa() => db.query(
    'consumo_itens',
    where: 'id_mesa = ?',
    whereArgs: [1],
    orderBy: 'id ASC',
  );

  test('a v67 cria a mesa e a coluna de ligacao', () async {
    final colunas = await db.rawQuery('PRAGMA table_info(consumo_itens);');
    expect(colunas.map((c) => c['name']), contains('id_mesa'));

    final mesas = await db.query('mesas');
    expect(mesas, hasLength(1));
  });

  test('item novo entra na mesa sem lancamento', () async {
    await adicionarItensNaMesa(db, 1, [item('Cerveja', 10)]);

    final itens = await itensDaMesa();
    expect(itens, hasLength(1));
    expect(itens.first['id_mesa'], 1);
    expect(itens.first['id_lancamento'], isNull);
  });

  test('pedir de novo soma na linha que ja existe', () async {
    await adicionarItensNaMesa(db, 1, [item('Cerveja', 10, idProduto: 7)]);
    await adicionarItensNaMesa(db, 1, [
      item('Cerveja', 10, qtd: 2, idProduto: 7),
    ]);

    final itens = await itensDaMesa();
    expect(itens, hasLength(1));
    expect(itens.first['quantidade'], 3);
  });

  test('o mesmo item duas vezes na mesma lista soma uma vez so', () async {
    await adicionarItensNaMesa(db, 1, [
      item('Cerveja', 10),
      item('Cerveja', 10),
    ]);

    final itens = await itensDaMesa();
    expect(itens, hasLength(1));
    expect(itens.first['quantidade'], 2);
  });

  test('preco diferente e outra linha', () async {
    await adicionarItensNaMesa(db, 1, [item('Cerveja', 10, idProduto: 7)]);
    await adicionarItensNaMesa(db, 1, [item('Cerveja', 12, idProduto: 7)]);

    expect(await itensDaMesa(), hasLength(2));
  });

  test('sem produto, o nome identifica, ignorando caixa e espaco', () async {
    await adicionarItensNaMesa(db, 1, [item('Cerveja Lata', 10)]);
    await adicionarItensNaMesa(db, 1, [item('  cerveja lata ', 10)]);

    final itens = await itensDaMesa();
    expect(itens, hasLength(1));
    expect(itens.first['quantidade'], 2);
  });

  group('mesa fechada nao se altera', () {
    Future<void> fechar(int idMesa) => db.update(
      'mesas',
      {'aberta': 0, 'valor_pago': 50.0, 'fechado_em': 123},
      where: 'id = ?',
      whereArgs: [idMesa],
    );

    test('nao entra item novo', () async {
      await fechar(1);

      expect(
        () => adicionarItensNaMesa(db, 1, [item('Cerveja', 10)]),
        throwsA(isA<MesaFechadaException>()),
      );
      expect(await itensDaMesa(), isEmpty);
    });

    test('nao soma no item que ja estava', () async {
      await adicionarItensNaMesa(db, 1, [item('Cerveja', 10)]);
      await fechar(1);

      expect(
        () => adicionarItensNaMesa(db, 1, [item('Cerveja', 10)]),
        throwsA(isA<MesaFechadaException>()),
      );
      final itens = await itensDaMesa();
      expect(itens.first['quantidade'], 1);
    });

    test('a quantidade de um item dela trava', () async {
      await adicionarItensNaMesa(db, 1, [item('Cerveja', 10)]);
      final idItem = (await itensDaMesa()).first['id'] as int;
      await fechar(1);

      expect(
        () => exigirMesaDoItemAberta(db, idItem),
        throwsA(isA<MesaFechadaException>()),
      );
    });

    test('com a mesa aberta, a quantidade do item passa', () async {
      await adicionarItensNaMesa(db, 1, [item('Cerveja', 10)]);
      final idItem = (await itensDaMesa()).first['id'] as int;

      await expectLater(exigirMesaDoItemAberta(db, idItem), completes);
    });

    test('item de conta antiga, sem mesa, nao e barrado', () async {
      final idItem = await db.insert('consumo_itens', {
        'nome': 'Lancado direto',
        'preco_unitario': 10.0,
        'quantidade': 1,
        'criado_em': 0,
      });

      await expectLater(exigirMesaDoItemAberta(db, idItem), completes);
    });

    test('mesa com lancamento nao se apaga', () async {
      await db.update(
        'mesas',
        {'aberta': 0, 'id_lancamento': 42, 'valor_pago': 50.0},
        where: 'id = ?',
        whereArgs: [1],
      );

      await expectLater(
        exigirMesaApagavel(db, 1),
        throwsA(
          isA<MesaFechadaException>().having(
            (e) => e.mensagem,
            'mensagem',
            contains('lançamento'),
          ),
        ),
      );
    });

    test('mesa aberta sem lancamento se apaga', () async {
      await expectLater(exigirMesaApagavel(db, 1), completes);
    });

    test('mesa fechada sem lancamento tambem nao se apaga', () async {
      await db.update(
        'mesas',
        {'aberta': 0},
        where: 'id = ?',
        whereArgs: [1],
      );

      expect(
        () => exigirMesaApagavel(db, 1),
        throwsA(isA<MesaFechadaException>()),
      );
    });

    test('mesa que nao existe conta como fechada', () async {
      expect(
        () => exigirMesaAberta(db, 999),
        throwsA(isA<MesaFechadaException>()),
      );
      expect(await mesaEstaAberta(db, 999), isFalse);
    });
  });

  test('item de outra mesa nao se mistura', () async {
    await db.insert('mesas', {
      'nome': 'Outra',
      'pessoas': 1,
      'taxa_servico': 0,
      'aberta': 1,
      'criado_em': 0,
      'atualizado_em': 0,
    });

    await adicionarItensNaMesa(db, 1, [item('Cerveja', 10)]);
    await adicionarItensNaMesa(db, 2, [item('Cerveja', 10)]);

    expect(await itensDaMesa(), hasLength(1));
  });
}
