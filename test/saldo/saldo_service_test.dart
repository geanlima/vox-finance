import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/core/service/saldo_service.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// O saldo e o numero que o usuario olha antes de decidir gastar. O que estes
/// testes seguram e que ele nunca conte dinheiro que ainda nao se moveu.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  final mes = DateTime(2026, 12, 10);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_saldo_');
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

  Future<int> conta({
    String descricao = 'Conta corrente',
    double saldoInicial = 0,
    bool ativa = true,
  }) => db.insert('conta_bancaria', {
    'descricao': descricao,
    'saldo_inicial': saldoInicial,
    'ativa': ativa ? 1 : 0,
  });

  Future<int> lancamento({
    required double valor,
    required bool receita,
    int? idConta,
    bool pago = true,
    DateTime? data,
  }) => db.insert('lancamentos', {
    'valor': valor,
    'descricao': receita ? 'Entrada' : 'Saida',
    'forma_pagamento': 0,
    'data_hora': (data ?? mes).millisecondsSinceEpoch,
    'pagamento_fatura': 0,
    'pago': pago ? 1 : 0,
    'categoria': 0,
    'grupo_parcelas': null,
    'id_conta': idConta,
    'tipo_movimento': receita ? 0 : 1,
    'tipo_despesa': 2,
  });

  Future<int> aPagar({
    required double valor,
    bool pago = false,
    DateTime? vencimento,
  }) => db.insert('conta_pagar', {
    'descricao': 'Luz',
    'valor': valor,
    'data_vencimento': (vencimento ?? mes).millisecondsSinceEpoch,
    'pago': pago ? 1 : 0,
    'grupo_parcelas': 'LUZ',
  });

  group('saldosDasContas', () {
    test('conta sem movimento mostra o saldo inicial informado', () async {
      await conta(saldoInicial: 250);

      final saldos = await saldosDasContas(db);

      expect(saldos, hasLength(1));
      expect(saldos.first.saldo, 250);
      expect(saldos.first.semMovimento, isTrue);
    });

    test('soma entradas e desconta saidas sobre o saldo inicial', () async {
      final id = await conta(saldoInicial: 100);
      await lancamento(valor: 400, receita: true, idConta: id);
      await lancamento(valor: 150, receita: false, idConta: id);

      final saldos = await saldosDasContas(db);

      expect(saldos.first.entradas, 400);
      expect(saldos.first.saidas, 150);
      expect(saldos.first.saldo, 350);
      expect(saldos.first.semMovimento, isFalse);
    });

    test('receita prevista nao entra no saldo', () async {
      final id = await conta(saldoInicial: 0);
      await lancamento(valor: 4000, receita: true, idConta: id, pago: false);

      final saldos = await saldosDasContas(db);

      expect(saldos.first.saldo, 0);
    });

    test('lancamento sem conta vinculada nao altera saldo nenhum', () async {
      await conta(saldoInicial: 50);
      await lancamento(valor: 900, receita: false);

      final saldos = await saldosDasContas(db);

      expect(saldos.first.saldo, 50);
    });

    test('saldo pode ficar negativo quando se gastou mais do que havia',
        () async {
      final id = await conta(saldoInicial: 100);
      await lancamento(valor: 300, receita: false, idConta: id);

      final saldos = await saldosDasContas(db);

      expect(saldos.first.saldo, -200);
    });

    test('conta inativa fica de fora por padrao e aparece quando pedida',
        () async {
      await conta(descricao: 'Antiga', saldoInicial: 70, ativa: false);

      expect(await saldosDasContas(db), isEmpty);
      expect(await saldosDasContas(db, somenteAtivas: false), hasLength(1));
    });

    test('somaDosSaldos junta todas as contas', () async {
      final a = await conta(descricao: 'A', saldoInicial: 100);
      await conta(descricao: 'B', saldoInicial: 400);
      await lancamento(valor: 50, receita: false, idConta: a);

      expect(somaDosSaldos(await saldosDasContas(db)), 450);
    });

    test('sem conta cadastrada o total e zero', () async {
      expect(somaDosSaldos(await saldosDasContas(db)), 0);
    });
  });

  group('resumoDoMes', () {
    test('entrou, saiu e sobrou contam somente o que foi liquidado', () async {
      final id = await conta();
      await lancamento(valor: 5000, receita: true, idConta: id);
      await lancamento(valor: 1200, receita: false, idConta: id);
      await lancamento(valor: 800, receita: true, idConta: id, pago: false);

      final resumo = await resumoDoMes(db, mes);

      expect(resumo.entrou, 5000);
      expect(resumo.saiu, 1200);
      expect(resumo.sobrou, 3800);
      expect(resumo.previstoAReceber, 800);
    });

    test('a pagar vem de conta_pagar em aberto', () async {
      await aPagar(valor: 300);
      await aPagar(valor: 200, pago: true);

      final resumo = await resumoDoMes(db, mes);

      expect(resumo.aPagar, 300);
    });

    test('sobrariaNoFim junta o previsto ao realizado', () async {
      final id = await conta();
      await lancamento(valor: 5000, receita: true, idConta: id);
      await lancamento(valor: 1000, receita: false, idConta: id);
      await lancamento(valor: 500, receita: true, idConta: id, pago: false);
      await aPagar(valor: 700);

      final resumo = await resumoDoMes(db, mes);

      expect(resumo.sobrou, 4000);
      expect(resumo.sobrariaNoFim, 3800);
    });

    test('mes anterior e mes seguinte ficam fora da conta', () async {
      final id = await conta();
      await lancamento(
        valor: 999,
        receita: true,
        idConta: id,
        data: DateTime(2026, 11, 30, 12),
      );
      await lancamento(
        valor: 777,
        receita: true,
        idConta: id,
        data: DateTime(2027, 1, 1, 12),
      );
      await aPagar(valor: 100, vencimento: DateTime(2027, 1, 5, 12));

      final resumo = await resumoDoMes(db, mes);

      expect(resumo.entrou, 0);
      expect(resumo.aPagar, 0);
    });

    test('mes sem nada devolve zeros em vez de nulo', () async {
      final resumo = await resumoDoMes(db, mes);

      expect(resumo.entrou, 0);
      expect(resumo.saiu, 0);
      expect(resumo.previstoAReceber, 0);
      expect(resumo.aPagar, 0);
      expect(resumo.sobrou, 0);
    });

    test('sobrou fica negativo quando se gastou mais do que entrou', () async {
      final id = await conta();
      await lancamento(valor: 1000, receita: true, idConta: id);
      await lancamento(valor: 1500, receita: false, idConta: id);

      final resumo = await resumoDoMes(db, mes);

      expect(resumo.sobrou, -500);
    });
  });
}
