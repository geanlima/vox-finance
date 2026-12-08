import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/core/enum/forma_pagamento.dart';
import 'package:vox_finance/ui/core/service/previsao_fluxo_caixa_service.dart';
import 'package:vox_finance/ui/core/service/renda_fixa_service.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';

/// A previsao soma o mesmo dinheiro a partir de tabelas que se sobrepoem
/// (parcela no credito, fatura e conta sintetica da fatura sao a mesma compra).
/// O que estes testes fixam, acima de tudo, e que ninguem e contado duas vezes.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  // Mes de referencia fixo: a projecao anda para frente a partir dele, e um
  // teste que usasse "hoje" mudaria de resultado com o calendario.
  final referencia = DateTime(2027, 1, 15);
  int ms(DateTime d) => d.millisecondsSinceEpoch;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_previsao_');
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

  Future<int> conta(
    DateTime vencimento, {
    double valor = 100,
    bool pago = false,
    String grupo = 'G1',
    FormaPagamento? forma,
    int? idCartao,
  }) => db.insert('conta_pagar', {
    'descricao': 'Conta',
    'valor': valor,
    'data_vencimento': ms(vencimento),
    'pago': pago ? 1 : 0,
    'grupo_parcelas': grupo,
    'forma_pagamento': forma?.index,
    'id_cartao': idCartao,
  });

  Future<int> receita(DateTime quando, {double valor = 500, String? grupo}) =>
      db.insert('lancamentos', {
        'valor': valor,
        'descricao': 'Receita',
        'forma_pagamento': FormaPagamento.transferencia.index,
        'data_hora': ms(quando),
        'pagamento_fatura': 0,
        'pago': 0,
        'categoria': 0,
        'tipo_movimento': TipoMovimento.receita.index,
        'tipo_despesa': 2,
        'grupo_parcelas': grupo,
      });

  Future<int> despesaFixa({
    double valor = 80,
    int dia = 10,
    bool ativo = true,
    bool automatico = true,
  }) => db.insert('despesas_fixas', {
    'descricao': 'Aluguel',
    'valor': valor,
    'dia_vencimento': dia,
    'ativo': ativo ? 1 : 0,
    'gerar_automatico': automatico ? 1 : 0,
    'criado_em': ms(DateTime(2026, 1, 1)),
  });

  Future<int> fonteRenda({
    double valor = 3000,
    int dia = 5,
    bool ativa = true,
    bool fixa = true,
  }) => db.insert('fontes_renda', {
    'nome': 'Salario',
    'valor_base': valor,
    'fixa': fixa ? 1 : 0,
    'dia_previsto': dia,
    'ativa': ativa ? 1 : 0,
  });

  Future<int> fatura(
    DateTime vencimento, {
    required int idCartao,
    double valor = 400,
    bool pago = false,
  }) => db.insert('fatura_cartao', {
    'id_cartao': idCartao,
    'ano': vencimento.year,
    'mes': vencimento.month,
    'data_fechamento': ms(vencimento.subtract(const Duration(days: 7))),
    'data_vencimento': ms(vencimento),
    'valor_total': valor,
    'pago': pago ? 1 : 0,
  });

  Future<PrevisaoFluxoCaixa> projetar({int meses = 6}) =>
      projetarFluxoCaixa(db, referencia: referencia, meses: meses);

  test('banco vazio projeta o horizonte pedido com tudo em zero', () async {
    final p = await projetar();

    expect(p.meses, hasLength(6));
    expect(p.meses.first.mes, DateTime(2027, 1, 1));
    expect(p.meses.last.mes, DateTime(2027, 6, 1));
    expect(p.totalEntradas, 0);
    expect(p.totalSaidas, 0);
    expect(p.vencidoEmAberto, 0);
    expect(p.primeiroMesNegativo, isNull);
  });

  test('o horizonte de 12 meses vai ate dezembro', () async {
    final p = await projetar(meses: 12);

    expect(p.meses, hasLength(12));
    expect(p.meses.last.mes, DateTime(2027, 12, 1));
  });

  test('conta em aberto cai no mes do vencimento e a paga nao entra', () async {
    await conta(DateTime(2027, 2, 10), valor: 100);
    await conta(DateTime(2027, 2, 20), valor: 50, pago: true);
    await conta(DateTime(2027, 3, 1), valor: 30);

    final p = await projetar();

    expect(p.meses[0].saidas, 0);
    expect(p.meses[1].saidas, 100);
    expect(p.meses[2].saidas, 30);
  });

  test('o acumulado soma os saldos mes a mes', () async {
    await receita(DateTime(2027, 1, 5), valor: 1000);
    await conta(DateTime(2027, 2, 10), valor: 400);
    await conta(DateTime(2027, 3, 10), valor: 900);

    final p = await projetar();

    expect(p.meses[0].saldo, 1000);
    expect(p.meses[0].acumulado, 1000);
    expect(p.meses[1].saldo, -400);
    expect(p.meses[1].acumulado, 600);
    expect(p.meses[2].acumulado, -300);
    expect(p.saldoFinal, -300);
  });

  test('o mes que fecha negativo e apontado', () async {
    await receita(DateTime(2027, 1, 5), valor: 100);
    await conta(DateTime(2027, 2, 10), valor: 700);

    final p = await projetar();

    expect(p.meses[0].negativo, isFalse);
    expect(p.meses[1].negativo, isTrue);
    expect(p.primeiroMesNegativo?.mes, DateTime(2027, 2, 1));
    expect(p.primeiroMesNegativo?.saldo, -700);
  });

  test('o que venceu antes do horizonte fica fora dos meses', () async {
    await conta(DateTime(2026, 11, 10), valor: 250);
    await fatura(DateTime(2026, 12, 5), idCartao: 1, valor: 150);

    final p = await projetar();

    expect(p.vencidoEmAberto, 400);
    expect(p.totalSaidas, 0);
  });

  group('cartao de credito', () {
    test('a fatura manda e as parcelas do mesmo mes nao somam', () async {
      await fatura(DateTime(2027, 2, 10), idCartao: 1, valor: 400);
      await conta(
        DateTime(2027, 2, 10),
        valor: 400,
        grupo: '${kGrupoFaturaCartao}_1_202702',
        forma: FormaPagamento.credito,
        idCartao: 1,
      );
      await conta(
        DateTime(2027, 2, 10),
        valor: 120,
        grupo: 'COMPRA1',
        forma: FormaPagamento.credito,
        idCartao: 1,
      );

      final p = await projetar();

      expect(p.meses[1].saidas, 400);
    });

    test('sem fatura salva, a conta sintetica responde pelo mes', () async {
      await conta(
        DateTime(2027, 2, 10),
        valor: 400,
        grupo: '${kGrupoFaturaCartao}_1_202702',
        forma: FormaPagamento.credito,
        idCartao: 1,
      );
      await conta(
        DateTime(2027, 2, 10),
        valor: 120,
        grupo: 'COMPRA1',
        forma: FormaPagamento.credito,
        idCartao: 1,
      );

      final p = await projetar();

      expect(p.meses[1].saidas, 400);
    });

    test('nos meses a frente, as parcelas soltas respondem', () async {
      await conta(
        DateTime(2027, 4, 10),
        valor: 120,
        grupo: 'COMPRA1',
        forma: FormaPagamento.credito,
        idCartao: 1,
      );
      await conta(
        DateTime(2027, 5, 10),
        valor: 120,
        grupo: 'COMPRA1',
        forma: FormaPagamento.credito,
        idCartao: 1,
      );

      final p = await projetar();

      expect(p.meses[3].saidas, 120);
      expect(p.meses[4].saidas, 120);
    });

    test('fatura paga nao entra na previsao', () async {
      await fatura(DateTime(2027, 2, 10), idCartao: 1, valor: 400, pago: true);

      final p = await projetar();

      expect(p.meses[1].saidas, 0);
    });

    test('cada cartao conta por si', () async {
      await fatura(DateTime(2027, 2, 10), idCartao: 1, valor: 400);
      await fatura(DateTime(2027, 2, 15), idCartao: 2, valor: 300);

      final p = await projetar();

      expect(p.meses[1].saidas, 700);
    });
  });

  group('despesa fixa', () {
    test('mes sem conta gerada entra pelo cadastro', () async {
      await despesaFixa(valor: 80);

      final p = await projetar();

      expect(p.totalSaidas, 80 * 6);
    });

    test('mes com conta gerada usa a conta, nao o cadastro', () async {
      final id = await despesaFixa(valor: 80);
      await conta(
        DateTime(2027, 2, 10),
        valor: 95,
        grupo: '${kGrupoDespesaFixa}_${id}_202702',
      );

      final p = await projetar();

      expect(p.meses[1].saidas, 95);
    });

    test('conta gerada e ja paga nao projeta o cadastro de novo', () async {
      final id = await despesaFixa(valor: 80);
      await conta(
        DateTime(2027, 1, 10),
        valor: 80,
        pago: true,
        grupo: '${kGrupoDespesaFixa}_${id}_202701',
      );

      final p = await projetar();

      expect(p.meses[0].saidas, 0);
    });

    test('despesa inativa ou sem geracao automatica nao projeta', () async {
      await despesaFixa(valor: 80, ativo: false);
      await despesaFixa(valor: 70, automatico: false);

      final p = await projetar();

      expect(p.totalSaidas, 0);
    });
  });

  group('renda fixa', () {
    test('mes sem lancamento gerado entra pelo cadastro', () async {
      await fonteRenda(valor: 3000);

      final p = await projetar();

      expect(p.totalEntradas, 3000 * 6);
    });

    test('mes ja gerado conta uma vez so, pelo lancamento', () async {
      final id = await fonteRenda(valor: 3000);
      await receita(
        DateTime(2027, 2, 5),
        valor: 3200,
        grupo: '${kGrupoRendaFixa}_${id}_202702',
      );

      final p = await projetar();

      expect(p.meses[1].entradas, 3200);
      expect(p.totalEntradas, 3200 + 3000 * 5);
    });

    // O servico de renda fixa e quem cria esses lancamentos. Chamar o proprio
    // servico, em vez de inserir a mao, e o que garante que o formato do grupo
    // continua combinando entre quem gera e quem projeta.
    test('o que o servico de renda fixa gerou nao e contado duas vezes', () async {
      await fonteRenda(valor: 3000);
      await gerarReceitasFixasDoMes(db, DateTime(2027, 1, 1));
      await gerarReceitasFixasDoMes(db, DateTime(2027, 2, 1));

      final p = await projetar();

      expect(p.totalEntradas, 3000 * 6);
      expect(p.meses[0].entradas, 3000);
      expect(p.meses[1].entradas, 3000);
    });

    test('fonte inativa ou variavel nao projeta', () async {
      await fonteRenda(valor: 3000, ativa: false);
      await fonteRenda(valor: 2000, fixa: false);

      final p = await projetar();

      expect(p.totalEntradas, 0);
    });

    test('receita avulsa lancada no futuro entra no mes dela', () async {
      await receita(DateTime(2027, 3, 20), valor: 750);

      final p = await projetar();

      expect(p.meses[2].entradas, 750);
      expect(p.totalEntradas, 750);
    });
  });

  test('horizonte menor que um mes ainda devolve um mes', () async {
    final p = await projetar(meses: 0);

    expect(p.meses, hasLength(1));
  });
}
