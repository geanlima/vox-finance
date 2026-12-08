import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/sync/sync_registry.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// As categorias padrão são semeadas pela migration, não digitadas pelo
/// usuário. Se cada instalação sorteasse um `sync_id` para elas, dois
/// aparelhos da mesma conta subiriam dois conjuntos completos com nomes iguais
/// e identidades diferentes — o servidor casa linha só por `sync_id`, então a
/// lista dobraria e nenhum sync desfaria. Derivar o id do conteúdo é o que
/// impede isso, e é o que estes testes vigiam.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  final temporarios = <Directory>[];

  Future<Database> bancoNovo() async {
    final dir = await Directory.systemTemp.createTemp('vox_ids_');
    temporarios.add(dir);
    return factory.openDatabase(
      '${dir.path}/teste.db',
      options: OpenDatabaseOptions(
        version: 64,
        onCreate: (db, v) => MigrationFactory.create(db, v),
      ),
    );
  }

  Future<Map<String, String>> categorias(Database db) async {
    final linhas = await db.query(
      'categorias_personalizadas',
      columns: ['nome', 'tipo_movimento', SyncCols.id],
    );
    return {
      for (final l in linhas)
        '${l['nome']}|${l['tipo_movimento']}': l[SyncCols.id] as String,
    };
  }

  tearDown(() async {
    for (final d in temporarios) {
      try {
        await d.delete(recursive: true);
      } catch (_) {}
    }
    temporarios.clear();
  });

  test('duas instalações independentes derivam os mesmos ids', () async {
    final a = await bancoNovo();
    final b = await bancoNovo();

    final catsA = await categorias(a);
    final catsB = await categorias(b);

    expect(catsA, isNotEmpty);
    expect(catsB.keys.toSet(), catsA.keys.toSet());
    // A igualdade inteira é o ponto: mesmo nome e tipo, mesmo `sync_id`.
    expect(catsB, catsA);

    await a.close();
    await b.close();
  });

  test('cada categoria tem id próprio', () async {
    final db = await bancoNovo();
    final cats = await categorias(db);

    expect(cats.values.toSet().length, cats.length);
    for (final id in cats.values) {
      expect(id, isNotEmpty);
    }
    await db.close();
  });

  test('o id sai em formato de UUID versão 5', () async {
    // O `sync_id` é coluna `uuid` no Postgres: um hash qualquer seria recusado
    // pelo servidor, e a linha nunca subiria.
    final db = await bancoNovo();
    final cats = await categorias(db);

    final formato = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    for (final entrada in cats.entries) {
      expect(formato.hasMatch(entrada.value), isTrue,
          reason: '${entrada.key} saiu como ${entrada.value}');
    }
    await db.close();
  });

  test('tipo de movimento separa categorias de mesmo nome', () async {
    final db = await bancoNovo();
    final linhas = await db.query(
      'categorias_personalizadas',
      columns: ['nome', 'tipo_movimento', SyncCols.id],
    );

    final porNome = <String, List<String>>{};
    for (final l in linhas) {
      porNome
          .putIfAbsent(l['nome'] as String, () => [])
          .add(l[SyncCols.id] as String);
    }
    // Onde houver homônimas em tipos diferentes, os ids têm de divergir.
    for (final entrada in porNome.entries) {
      expect(entrada.value.toSet().length, entrada.value.length,
          reason: 'ids repetidos para "${entrada.key}"');
    }
    await db.close();
  });
}
