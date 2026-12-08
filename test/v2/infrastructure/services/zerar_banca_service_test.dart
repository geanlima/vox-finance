import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/v2/infrastructure/services/zerar_banca_service.dart';

/// Data de corte usada na maioria dos testes
const _corte = '2024-12-01';

void main() {
  group('ZerarBancaService', () {
    late Database db;
    late ZerarBancaService service;

    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      db = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await _createTables(db);
            await _insertTestData(db);
          },
        ),
      );
      service = ZerarBancaService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('apaga movimentos anteriores à data e mantém os demais', () async {
      final resultado = await service.zerarBanca(dataInicio: _corte);

      expect(resultado.movimentosDeletados, 1);
      expect(resultado.dataZerada, _corte);
      expect(resultado.mensagem, contains('Banca zerada com sucesso'));

      final datas = await _coluna(db, 'movimentos', 'data');
      expect(datas, isNot(contains('2024-10-15')));
      // a data de corte é inclusiva: o movimento do próprio dia permanece
      expect(datas, containsAll(<String>['2024-12-01', '2024-12-15']));
    });

    test('mantém parcelamentos do mês de corte em diante', () async {
      final resultado = await service.zerarBanca(dataInicio: _corte);

      // dez/2024 e jan/2025 ficam; jan/2024 (pago) e nov/2024 saem
      expect(resultado.parcelamentosMantidos, 2);
      expect(resultado.parcelamentosRemovidos, 2);

      final descricoes = await _coluna(db, 'parcelamentos', 'descricao');
      expect(descricoes, containsAll(<String>['Parcela dez', 'Parcela jan 25']));
      expect(descricoes, isNot(contains('Parcela nov')));
      expect(descricoes, isNot(contains('Parcela jan 24 paga')));
    });

    test('remove despesas fixas e variáveis de meses anteriores', () async {
      // regressão: a versão anterior escrevia em despesas_variaveis.
      // data_pagamento_iso, coluna que não existe no schema, e a transação
      // inteira era revertida.
      final resultado = await service.zerarBanca(dataInicio: _corte);

      expect(resultado.despesasFixasRemovidas, 1);
      expect(resultado.despesasVariaveisRemovidas, 1);

      final fixas = await _coluna(db, 'despesas_fixas', 'descricao');
      expect(fixas, <String>['Aluguel dez']);

      final variaveis = await _coluna(db, 'despesas_variaveis', 'descricao');
      expect(variaveis, <String>['Mercado dez']);
    });

    test('preserva o status original das despesas mantidas', () async {
      await service.zerarBanca(dataInicio: _corte);

      final fixa = await db.query('despesas_fixas', limit: 1);
      expect(fixa.first['status'], 'a_pagar');
      expect(fixa.first['data_pagamento_iso'], isNull);
    });

    test('remove ganhos anteriores e não altera o status dos mantidos',
        () async {
      // regressão: a versão anterior marcava ganhos pendentes antigos como
      // 'recebido', aumentando a receita em vez de zerar o histórico.
      final resultado = await service.zerarBanca(dataInicio: _corte);

      expect(resultado.ganhosRemovidos, 1);

      final ganhos = await db.query('ganhos');
      expect(ganhos, hasLength(1));
      expect(ganhos.first['data_iso'], '2024-12-05');
      expect(ganhos.first['status'], 'pendente');
    });

    test('totalRemovido soma todas as tabelas', () async {
      final resultado = await service.zerarBanca(dataInicio: _corte);

      expect(
        resultado.totalRemovido,
        resultado.movimentosDeletados +
            resultado.parcelamentosRemovidos +
            resultado.despesasFixasRemovidas +
            resultado.despesasVariaveisRemovidas +
            resultado.ganhosRemovidos,
      );
      expect(resultado.totalRemovido, 6);
    });

    test('sem data usa hoje', () async {
      final resultado = await service.zerarBanca();

      final hoje = DateTime.now().toIso8601String().split('T')[0];
      expect(resultado.dataZerada, hoje);
    });

    test('rejeita data fora do formato yyyy-MM-dd', () async {
      await expectLater(
        service.zerarBanca(dataInicio: '01/12/2024'),
        throwsArgumentError,
      );
    });

    test('rejeita data inexistente no calendário', () async {
      await expectLater(
        service.zerarBanca(dataInicio: '2024-02-31'),
        throwsArgumentError,
      );
    });

    test('data inválida não apaga nada', () async {
      final antes = await _contar(db, 'movimentos');

      await expectLater(
        service.zerarBanca(dataInicio: 'ontem'),
        throwsArgumentError,
      );

      expect(await _contar(db, 'movimentos'), antes);
      expect(await _contar(db, 'parcelamentos'), 4);
      expect(await _contar(db, 'ganhos'), 2);
    });
  });
}

Future<List<String>> _coluna(Database db, String tabela, String coluna) async {
  final rows = await db.query(tabela, columns: [coluna]);
  return rows.map((r) => r[coluna] as String).toList();
}

Future<int> _contar(Database db, String tabela) async {
  final rows = await db.rawQuery('SELECT COUNT(*) AS total FROM $tabela');
  return (rows.first['total'] as int?) ?? 0;
}

/// Schema espelhando as migrations reais do app (v1, v7, v8, v9, v10).
Future<void> _createTables(Database db) async {
  // migration_v1
  await db.execute('''
    CREATE TABLE IF NOT EXISTS categorias (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nome TEXT NOT NULL,
      tipo TEXT NOT NULL,
      ativo INTEGER NOT NULL DEFAULT 1
    );
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS formas_pagamento (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nome TEXT NOT NULL,
      tipo TEXT NOT NULL,
      ativo INTEGER NOT NULL DEFAULT 1
    );
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS movimentos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      data TEXT NOT NULL,
      valor_centavos INTEGER NOT NULL,
      direcao TEXT NOT NULL,
      categoria_id INTEGER,
      forma_pagamento_id INTEGER,
      observacao TEXT,
      criado_em TEXT NOT NULL,
      atualizado_em TEXT,
      FOREIGN KEY(categoria_id) REFERENCES categorias(id),
      FOREIGN KEY(forma_pagamento_id) REFERENCES formas_pagamento(id)
    );
  ''');

  // migration_v7_ganhos
  await db.execute('''
    CREATE TABLE IF NOT EXISTS ganhos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      descricao TEXT NOT NULL,
      valor_centavos INTEGER NOT NULL,
      data_iso TEXT NOT NULL,
      status TEXT NOT NULL CHECK(status IN ('pendente','recebido')),
      ano_ref INTEGER NOT NULL,
      mes_ref INTEGER NOT NULL,
      criado_em TEXT NOT NULL DEFAULT (datetime('now')),
      atualizado_em TEXT
    );
  ''');

  // migration_v8_despesas_fixas
  await db.execute('''
    CREATE TABLE IF NOT EXISTS despesas_fixas (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      descricao TEXT NOT NULL,
      valor_centavos INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'a_pagar',
      ano_ref INTEGER NOT NULL,
      mes_ref INTEGER NOT NULL,
      categoria_id INTEGER,
      forma_pagamento_id INTEGER,
      data_pagamento_iso TEXT,
      repetir_1_mes INTEGER NOT NULL DEFAULT 0,
      ajustar_data_pagamento INTEGER NOT NULL DEFAULT 0,
      dia_renovacao INTEGER,
      recibo_path TEXT,
      criado_em TEXT NOT NULL DEFAULT (datetime('now')),
      atualizado_em TEXT
    );
  ''');

  // migration_v9_despesas_variaveis (sem data_pagamento_iso, de propósito)
  await db.execute('''
    CREATE TABLE IF NOT EXISTS despesas_variaveis (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      descricao TEXT NOT NULL,
      categoria_id INTEGER,
      data_gasto_iso TEXT,
      valor_centavos INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'a_pagar',
      ano_ref INTEGER NOT NULL,
      mes_ref INTEGER NOT NULL,
      forma_pagamento_id INTEGER,
      criado_em TEXT NOT NULL DEFAULT (datetime('now')),
      atualizado_em TEXT,
      FOREIGN KEY(categoria_id) REFERENCES categorias(id),
      FOREIGN KEY(forma_pagamento_id) REFERENCES formas_pagamento(id)
    );
  ''');

  // migration_v10_parcelamentos
  await db.execute('''
    CREATE TABLE IF NOT EXISTS parcelamentos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      data_compra_iso TEXT NOT NULL,
      descricao TEXT NOT NULL,
      categoria_id INTEGER,
      numero_parcela INTEGER NOT NULL,
      total_parcelas INTEGER NOT NULL,
      valor_parcela_centavos INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'a_pagar',
      data_pagamento_iso TEXT,
      ano_ref INTEGER NOT NULL,
      mes_ref INTEGER NOT NULL,
      forma_pagamento_id INTEGER,
      duplicar_parcela INTEGER NOT NULL DEFAULT 0,
      criado_em TEXT NOT NULL DEFAULT (datetime('now')),
      atualizado_em TEXT,
      FOREIGN KEY(categoria_id) REFERENCES categorias(id),
      FOREIGN KEY(forma_pagamento_id) REFERENCES formas_pagamento(id)
    );
  ''');
}

Future<void> _insertTestData(Database db) async {
  await db.insert('categorias', {
    'nome': 'Alimentação',
    'tipo': 'variavel',
    'ativo': 1,
  });

  await db.insert('formas_pagamento', {
    'nome': 'Dinheiro',
    'tipo': 'dinheiro',
    'ativo': 1,
  });

  // Movimentos: só o de outubro é anterior ao corte
  for (final m in <Map<String, Object?>>[
    {'data': '2024-10-15', 'valor_centavos': 50000, 'direcao': 'entrada'},
    {'data': '2024-12-01', 'valor_centavos': 10000, 'direcao': 'entrada'},
    {'data': '2024-12-15', 'valor_centavos': 30000, 'direcao': 'saida'},
  ]) {
    await db.insert('movimentos', {
      ...m,
      'categoria_id': 1,
      'forma_pagamento_id': 1,
      'criado_em': '2024-01-01T00:00:00.000',
    });
  }

  // Parcelamentos: jan/24 (pago) e nov/24 saem; dez/24 e jan/25 ficam
  for (final p in <Map<String, Object?>>[
    {
      'descricao': 'Parcela jan 24 paga',
      'ano_ref': 2024,
      'mes_ref': 1,
      'status': 'pago',
      'data_pagamento_iso': '2024-01-10',
    },
    {
      'descricao': 'Parcela nov',
      'ano_ref': 2024,
      'mes_ref': 11,
      'status': 'a_pagar',
    },
    {
      'descricao': 'Parcela dez',
      'ano_ref': 2024,
      'mes_ref': 12,
      'status': 'a_pagar',
    },
    {
      'descricao': 'Parcela jan 25',
      'ano_ref': 2025,
      'mes_ref': 1,
      'status': 'a_pagar',
    },
  ]) {
    await db.insert('parcelamentos', {
      ...p,
      'data_compra_iso': '2024-01-05',
      'numero_parcela': 1,
      'total_parcelas': 12,
      'valor_parcela_centavos': 20000,
    });
  }

  // Despesas fixas
  await db.insert('despesas_fixas', {
    'descricao': 'Aluguel nov',
    'valor_centavos': 150000,
    'status': 'a_pagar',
    'ano_ref': 2024,
    'mes_ref': 11,
  });
  await db.insert('despesas_fixas', {
    'descricao': 'Aluguel dez',
    'valor_centavos': 150000,
    'status': 'a_pagar',
    'ano_ref': 2024,
    'mes_ref': 12,
  });

  // Despesas variáveis
  await db.insert('despesas_variaveis', {
    'descricao': 'Mercado out',
    'valor_centavos': 25000,
    'status': 'a_pagar',
    'ano_ref': 2024,
    'mes_ref': 10,
  });
  await db.insert('despesas_variaveis', {
    'descricao': 'Mercado dez',
    'valor_centavos': 25000,
    'status': 'a_pagar',
    'ano_ref': 2024,
    'mes_ref': 12,
  });

  // Ganhos: o de outubro sai, o de dezembro fica pendente
  await db.insert('ganhos', {
    'descricao': 'Salário out',
    'valor_centavos': 500000,
    'data_iso': '2024-10-01',
    'status': 'pendente',
    'ano_ref': 2024,
    'mes_ref': 10,
  });
  await db.insert('ganhos', {
    'descricao': 'Salário dez',
    'valor_centavos': 500000,
    'data_iso': '2024-12-05',
    'status': 'pendente',
    'ano_ref': 2024,
    'mes_ref': 12,
  });
}
