import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/sync/sync_registry.dart';
import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';
import 'package:vox_finance/ui/data/models/produto.dart';
import 'package:vox_finance/ui/data/modules/produtos/produto_repository.dart';

/// O catálogo é o que sobra depois da foto: se ele duplicar item a cada
/// cardápio lido, a tela de lançar conta fica inutilizável em um mês.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_catalogo_');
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

  Future<List<Map<String, Object?>>> produtos() => db.query(
        'produtos',
        orderBy: 'nome COLLATE NOCASE',
      );

  Future<int> criarLocal(String nome) {
    final agora = DateTime.now().millisecondsSinceEpoch;
    return db.insert('estabelecimentos', {
      'nome': nome,
      'criado_em': agora,
      'atualizado_em': agora,
    });
  }

  group('schema do cardápio', () {
    test('produtos, consumo_itens e estabelecimentos tem colunas de sync',
        () async {
      for (final tabela in ['produtos', 'consumo_itens', 'estabelecimentos']) {
        final info = await db.rawQuery('PRAGMA table_info($tabela);');
        final colunas = info.map((c) => c['name'] as String).toSet();

        expect(colunas, isNotEmpty, reason: '$tabela nao foi criada');
        for (final esperada in SyncCols.todas) {
          expect(
            colunas,
            contains(esperada),
            reason: '$esperada faltando em $tabela',
          );
        }
      }
    });

    test('as tres tabelas estao no registro de sync', () {
      final nomes = kSyncTables.map((t) => t.nome).toSet();

      expect(
        nomes,
        containsAll(['estabelecimentos', 'produtos', 'consumo_itens']),
      );
    });

    test('produtos aponta para estabelecimentos no registro de sync', () {
      final produtos = kSyncTables.firstWhere((t) => t.nome == 'produtos');

      expect(produtos.fks['id_estabelecimento'], 'estabelecimentos');
    });

    test('item de conta sem lancamento e aceito', () async {
      // A tela monta a conta antes de o lançamento existir, e a FK do SQLite
      // não é fiscalizada neste projeto (`PRAGMA foreign_keys` fica off).
      final id = await db.insert('consumo_itens', {
        'nome': 'Mussarela',
        'preco_unitario': 45.0,
        'quantidade': 1,
        'criado_em': DateTime.now().millisecondsSinceEpoch,
      });

      expect(id, greaterThan(0));
    });
  });

  group('importar cardapio no catalogo', () {
    test('itens novos entram no catalogo', () async {
      final local = await criarLocal('Pizzaria do Joao');

      final r = await aplicarCardapioNoCatalogo(
        db,
        const [
          ItemCardapio(nome: 'Mussarela', preco: 45),
          ItemCardapio(nome: 'Calabresa', preco: 48),
        ],
        idEstabelecimento: local,
      );

      expect(r.novos, 2);
      expect(r.atualizados, 0);
      expect(await produtos(), hasLength(2));
    });

    test('ler o mesmo cardapio de novo atualiza o preco, nao duplica',
        () async {
      final local = await criarLocal('Pizzaria do Joao');

      await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Mussarela', preco: 45)],
        idEstabelecimento: local,
      );

      final r = await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Mussarela', preco: 52)],
        idEstabelecimento: local,
      );

      expect(r.novos, 0);
      expect(r.atualizados, 1);

      final linhas = await produtos();
      expect(linhas, hasLength(1));
      expect(linhas.single['preco'], 52.0);
    });

    test('maiuscula e minuscula sao o mesmo item', () async {
      final local = await criarLocal('Bar da Esquina');

      await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Mussarela', preco: 45)],
        idEstabelecimento: local,
      );

      final r = await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'MUSSARELA', preco: 50)],
        idEstabelecimento: local,
      );

      expect(r.atualizados, 1);
      expect(await produtos(), hasLength(1));
    });

    test('o mesmo nome em locais diferentes sao dois produtos', () async {
      final pizzaria = await criarLocal('Pizzaria do Joao');
      final bar = await criarLocal('Bar da Esquina');

      await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Coca lata', preco: 7)],
        idEstabelecimento: pizzaria,
      );
      await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Coca lata', preco: 5)],
        idEstabelecimento: bar,
      );

      final linhas = await produtos();
      expect(linhas, hasLength(2));
      expect(linhas.map((l) => l['preco']).toSet(), {7.0, 5.0});
    });

    test('cardapio sem local tambem funde entre si', () async {
      await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Pastel', preco: 9)],
      );

      final r = await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Pastel', preco: 10)],
      );

      expect(r.atualizados, 1);
      final linhas = await produtos();
      expect(linhas.single['id_estabelecimento'], isNull);
      expect(linhas.single['preco'], 10.0);
    });

    test('produto sem local nao se confunde com o do mesmo nome num local',
        () async {
      final feira = await criarLocal('Feira');

      await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Pastel', preco: 9)],
      );
      await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: 'Pastel', preco: 12)],
        idEstabelecimento: feira,
      );

      expect(await produtos(), hasLength(2));
    });

    test('nome em branco e ignorado', () async {
      final r = await aplicarCardapioNoCatalogo(
        db,
        const [ItemCardapio(nome: '   ', preco: 9)],
      );

      expect(r.total, 0);
      expect(await produtos(), isEmpty);
    });
  });

  group('Produto.copyWith', () {
    Produto base() => Produto(
          nome: 'Mussarela',
          preco: 45,
          idEstabelecimento: 7,
          criadoEm: DateTime(2026, 12, 1),
          atualizadoEm: DateTime(2026, 12, 1),
        );

    test('nao mexer no local mantem o que estava la', () {
      expect(base().copyWith(preco: 50).idEstabelecimento, 7);
    });

    test('passar nulo tira o produto do local', () {
      // A tela de edicao escolhe "Sem local"; sem a sentinela do copyWith o
      // nulo era lido como "nao informado" e nada acontecia.
      expect(base().copyWith(idEstabelecimento: null).idEstabelecimento, isNull);
    });
  });

  group('apagar produtos', () {
    /// Cria um produto e um item de consumo apontando para ele.
    Future<(int, int)> produtoConsumido({int? idLocal}) async {
      final idProduto = await db.insert('produtos', {
        'nome': 'Cerveja',
        'preco': 10.0,
        'id_estabelecimento': idLocal,
        'criado_em': 0,
        'atualizado_em': 0,
      });

      final idItem = await db.insert('consumo_itens', {
        'id_produto': idProduto,
        'nome': 'Cerveja',
        'preco_unitario': 10.0,
        'quantidade': 2,
        'criado_em': 0,
      });

      return (idProduto, idItem);
    }

    Future<Map<String, Object?>> item(int id) async =>
        (await db.query('consumo_itens', where: 'id = ?', whereArgs: [id]))
            .first;

    test('apagar um produto solta o item de consumo, sem apaga-lo', () async {
      final (idProduto, idItem) = await produtoConsumido();

      expect(await apagarProdutos(db, idProduto: idProduto), 1);
      expect(await produtos(), isEmpty);

      // A conta de marco continua inteira: ela guarda nome e preco proprios.
      final consumido = await item(idItem);
      expect(consumido['id_produto'], isNull);
      expect(consumido['nome'], 'Cerveja');
      expect(consumido['preco_unitario'], 10.0);
      expect(consumido['quantidade'], 2);
    });

    test('apagar o cardapio de um local nao encosta em outro', () async {
      final a = await criarLocal('A');
      final b = await criarLocal('B');
      await produtoConsumido(idLocal: a);
      await produtoConsumido(idLocal: b);

      expect(await apagarProdutos(db, idEstabelecimento: a), 1);

      final restantes = await produtos();
      expect(restantes, hasLength(1));
      expect(restantes.first['id_estabelecimento'], b);
    });

    test('apagar os sem local nao encosta nos que tem local', () async {
      final a = await criarLocal('A');
      await produtoConsumido(idLocal: a);
      await produtoConsumido();
      await produtoConsumido();

      expect(await apagarProdutos(db, semLocal: true), 2);

      final restantes = await produtos();
      expect(restantes, hasLength(1));
      expect(restantes.first['id_estabelecimento'], a);
    });

    test('filtro que nao acha nada devolve zero sem reclamar', () async {
      expect(await apagarProdutos(db, semLocal: true), 0);
    });

    test('sem filtro, ou com dois, e erro de programacao', () async {
      expect(() => apagarProdutos(db), throwsArgumentError);
      expect(
        () => apagarProdutos(db, idProduto: 1, semLocal: true),
        throwsArgumentError,
      );
    });
  });
}
