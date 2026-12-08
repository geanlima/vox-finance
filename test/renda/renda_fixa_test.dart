import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/core/service/renda_fixa_service.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// A geracao roda toda vez que a Home abre. O que estes testes seguram e que
/// ela nao duplique a receita do mes e nao reescreva o que ja foi recebido.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  final mes = DateTime(2026, 12, 1);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_renda_');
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

  Future<int> fonte({
    String nome = 'Salário',
    double valor = 4000,
    bool fixa = true,
    bool ativa = true,
    int? diaPrevisto = 5,
  }) => db.insert('fontes_renda', {
    'nome': nome,
    'valor_base': valor,
    'fixa': fixa ? 1 : 0,
    'ativa': ativa ? 1 : 0,
    'dia_previsto': diaPrevisto,
    'incluir_na_renda_diaria': 0,
  });

  Future<List<Map<String, Object?>>> receitas() =>
      db.query('lancamentos', orderBy: 'id');

  Future<int> quantas() async =>
      Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM lancamentos'),
      ) ??
      0;

  test('gera a receita prevista no dia da fonte', () async {
    await fonte();

    final criadas = await gerarReceitasFixasDoMes(db, mes);

    expect(criadas, 1);
    final linha = (await receitas()).single;
    expect(linha['descricao'], 'Salário');
    expect(linha['valor'], 4000);
    // Nasce prevista, nao recebida: o dinheiro ainda nao caiu.
    expect(linha['pago'], 0);
    expect(linha['tipo_movimento'], 0);
    final quando = DateTime.fromMillisecondsSinceEpoch(
      linha['data_hora'] as int,
    );
    expect(quando.day, 5);
    expect(quando.month, 12);
  });

  test('rodar de novo no mesmo mes nao duplica', () async {
    await fonte();

    await gerarReceitasFixasDoMes(db, mes);
    final segunda = await gerarReceitasFixasDoMes(db, mes);

    expect(segunda, 0);
    expect(await quantas(), 1);
  });

  test('fonte variavel nao gera nada', () async {
    await fonte(fixa: false);

    expect(await gerarReceitasFixasDoMes(db, mes), 0);
    expect(await quantas(), 0);
  });

  test('fonte inativa nao gera nada', () async {
    await fonte(ativa: false);

    expect(await gerarReceitasFixasDoMes(db, mes), 0);
  });

  test('fonte sem valor nao gera nada', () async {
    await fonte(valor: 0);

    expect(await gerarReceitasFixasDoMes(db, mes), 0);
  });

  test('sem dia previsto, cai no dia 1', () async {
    await fonte(diaPrevisto: null);

    await gerarReceitasFixasDoMes(db, mes);

    final quando = DateTime.fromMillisecondsSinceEpoch(
      (await receitas()).single['data_hora'] as int,
    );
    expect(quando.day, 1);
  });

  test('dia 31 em mes de 30 cai no ultimo dia', () async {
    await fonte(diaPrevisto: 31);

    await gerarReceitasFixasDoMes(db, DateTime(2026, 11, 1));

    final quando = DateTime.fromMillisecondsSinceEpoch(
      (await receitas()).single['data_hora'] as int,
    );
    expect(quando.day, 30);
  });

  test('aumento de salario vale para a receita ainda nao recebida', () async {
    final id = await fonte(valor: 4000);
    await gerarReceitasFixasDoMes(db, mes);

    await db.update(
      'fontes_renda',
      {'valor_base': 4500.0},
      where: 'id = ?',
      whereArgs: [id],
    );
    await gerarReceitasFixasDoMes(db, mes);

    expect((await receitas()).single['valor'], 4500);
    expect(await quantas(), 1);
  });

  // O caso inverso do anterior: depois de recebida, o valor e um fato.
  test('receita ja recebida nao e reescrita pelo cadastro', () async {
    final id = await fonte(valor: 4000);
    await gerarReceitasFixasDoMes(db, mes);
    await db.update('lancamentos', {'pago': 1, 'valor': 3980.0});

    await db.update(
      'fontes_renda',
      {'valor_base': 4500.0},
      where: 'id = ?',
      whereArgs: [id],
    );
    await gerarReceitasFixasDoMes(db, mes);

    expect((await receitas()).single['valor'], 3980);
  });

  test('cada mes tem a sua receita', () async {
    await fonte();

    await gerarReceitasFixasDoMes(db, DateTime(2026, 11, 1));
    await gerarReceitasFixasDoMes(db, DateTime(2026, 12, 1));

    expect(await quantas(), 2);
  });

  test('mes inteiro antes da data de inicio de uso e ignorado', () async {
    await fonte();

    final criadas = await gerarReceitasFixasDoMes(
      db,
      DateTime(2026, 1, 1),
      dataInicioUso: DateTime(2026, 6, 1),
    );

    expect(criadas, 0);
    expect(await quantas(), 0);
  });
}
