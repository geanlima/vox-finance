import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/core/service/limpar_historico_service.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// A limpeza apaga de verdade e nao tem volta, entao o que ela NAO apaga
/// importa tanto quanto o que apaga. Estes testes fixam as duas metades.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  final corte = DateTime(2026, 6, 1);
  int ms(DateTime d) => d.millisecondsSinceEpoch;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_limpar_');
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

  Future<int> lancamento(DateTime quando, {bool pago = true}) =>
      db.insert('lancamentos', {
        'valor': 50.0,
        'descricao': 'Teste',
        'forma_pagamento': 0,
        'data_hora': ms(quando),
        'pagamento_fatura': 0,
        'pago': pago ? 1 : 0,
        'categoria': 0,
        'tipo_movimento': 1,
        'tipo_despesa': 2,
      });

  Future<int> conta(
    DateTime vencimento, {
    bool pago = true,
    int? idLancamento,
  }) => db.insert('conta_pagar', {
    'descricao': 'Conta',
    'valor': 50.0,
    'data_vencimento': ms(vencimento),
    'pago': pago ? 1 : 0,
    'grupo_parcelas': 'G1',
    'id_lancamento': idLancamento,
  });

  Future<int> quantos(String tabela) async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $tabela')) ??
      0;

  test('apaga o que e anterior e preserva o que e posterior', () async {
    await lancamento(DateTime(2026, 5, 20));
    await lancamento(DateTime(2026, 5, 31));
    await lancamento(DateTime(2026, 6, 1));
    await lancamento(DateTime(2026, 7, 10));

    final r = await limparHistoricoAnteriorA(db, corte: corte);

    expect(r.lancamentosRemovidos, 2);
    expect(await quantos('lancamentos'), 2);
  });

  test('o proprio dia do corte nao e apagado', () async {
    await lancamento(DateTime(2026, 6, 1, 23, 59));

    final r = await limparHistoricoAnteriorA(db, corte: corte);

    expect(r.lancamentosRemovidos, 0);
    expect(await quantos('lancamentos'), 1);
  });

  test('debito vigente antigo sobrevive quando pedido', () async {
    await conta(DateTime(2026, 3, 10), pago: true);
    await conta(DateTime(2026, 3, 10), pago: false);

    final r = await limparHistoricoAnteriorA(db, corte: corte);

    expect(r.contasRemovidas, 1);
    expect(r.contasMantidas, 1);
    expect(await quantos('conta_pagar'), 1);
  });

  test('sem manter vigentes, o corte e so por data', () async {
    await conta(DateTime(2026, 3, 10), pago: true);
    await conta(DateTime(2026, 3, 10), pago: false);
    await lancamento(DateTime(2026, 3, 10), pago: false);

    final r = await limparHistoricoAnteriorA(
      db,
      corte: corte,
      manterDebitosVigentes: false,
    );

    expect(r.contasRemovidas, 2);
    expect(r.contasMantidas, 0);
    expect(await quantos('conta_pagar'), 0);
    expect(await quantos('lancamentos'), 0);
  });

  // Sem PRAGMA foreign_keys, apagar o lancamento nao limpa quem apontava para
  // ele: a conta mantida ficaria com um id que nao existe mais.
  test('conta que fica nao aponta para lancamento que saiu', () async {
    final idAntigo = await lancamento(DateTime(2026, 2, 1));
    await conta(DateTime(2026, 2, 1), pago: false, idLancamento: idAntigo);

    await limparHistoricoAnteriorA(db, corte: corte);

    final linhas = await db.query('conta_pagar', columns: ['id_lancamento']);
    expect(linhas, hasLength(1));
    expect(linhas.first['id_lancamento'], isNull);
  });

  test('mesa aberta antiga nao e apagada', () async {
    await db.insert('mesas', {
      'nome': 'Mesa velha',
      'pessoas': 1,
      'taxa_servico': 0.0,
      'aberta': 1,
      'criado_em': ms(DateTime(2026, 1, 1)),
      'atualizado_em': ms(DateTime(2026, 1, 1)),
    });
    await db.insert('mesas', {
      'nome': 'Mesa fechada',
      'pessoas': 1,
      'taxa_servico': 0.0,
      'aberta': 0,
      'fechado_em': ms(DateTime(2026, 1, 2)),
      'criado_em': ms(DateTime(2026, 1, 1)),
      'atualizado_em': ms(DateTime(2026, 1, 2)),
    });

    final r = await limparHistoricoAnteriorA(db, corte: corte);

    expect(r.mesasRemovidas, 1);
    final restantes = await db.query('mesas', columns: ['nome']);
    expect(restantes.single['nome'], 'Mesa velha');
  });

  test('banco sem historico antigo nao apaga nada', () async {
    await lancamento(DateTime(2026, 8, 1));

    final r = await limparHistoricoAnteriorA(db, corte: corte);

    expect(r.nadaParaApagar, isTrue);
    expect(r.totalRemovido, 0);
    expect(await quantos('lancamentos'), 1);
  });

  test('os cadastros nao sao tocados', () async {
    await db.insert('conta_bancaria', {'descricao': 'Nubank', 'ativa': 1});
    await lancamento(DateTime(2026, 1, 5));

    await limparHistoricoAnteriorA(db, corte: corte);

    expect(await quantos('conta_bancaria'), 1);
  });
}
