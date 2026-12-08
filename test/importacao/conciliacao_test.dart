import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vox_finance/ui/core/enum/categoria.dart';
import 'package:vox_finance/ui/core/service/importacao/conciliacao_service.dart';
import 'package:vox_finance/ui/core/service/importacao/leitor_extrato.dart';
import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';
import 'package:vox_finance/ui/data/database/database_config.dart';
import 'package:vox_finance/ui/data/migrations/migration_factory.dart';

/// A conciliacao e a parte que decide o que **nao** entra. Errar para o lado
/// de gravar duplica o mes do usuario, e desfazer cinquenta duplicatas a mao e
/// inviavel -- por isso o que ela recusa importa tanto quanto o que ela aceita.
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  late Directory dir;
  late Database db;

  int ms(DateTime d) => d.millisecondsSinceEpoch;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vox_conciliacao_');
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

  Future<int> lancamento({
    required DateTime quando,
    required double valor,
    String descricao = 'Digitado',
    int tipoMovimento = 1,
    int? idConta,
    String? idExterno,
  }) => db.insert('lancamentos', {
    'valor': valor,
    'descricao': descricao,
    'forma_pagamento': 1,
    'data_hora': ms(quando),
    'pagamento_fatura': 0,
    'pago': 1,
    'categoria': 0,
    'tipo_movimento': tipoMovimento,
    'tipo_despesa': 1,
    'id_conta': idConta,
    'id_externo': idExterno,
  });

  MovimentoImportado mov({
    required DateTime data,
    required double valor,
    String descricao = 'COMPRA MERCADO',
    TipoMovimentoImportado tipo = TipoMovimentoImportado.saida,
    String? idBanco,
  }) => MovimentoImportado(
    data: data,
    descricao: descricao,
    valor: valor,
    tipo: tipo,
    idBanco: idBanco,
  );

  Future<int> quantosLancamentos() async =>
      Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM lancamentos'),
      ) ??
      0;

  group('coluna id_externo', () {
    test('a migration criou a coluna no banco novo', () async {
      final colunas = await db.rawQuery('PRAGMA table_info(lancamentos)');
      expect(colunas.any((c) => c['name'] == 'id_externo'), isTrue);
    });
  });

  group('classificacao', () {
    test('banco vazio: tudo e novo e tudo vem marcado', () async {
      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(data: DateTime(2026, 1, 6, 12), valor: 189.90),
          mov(data: DateTime(2026, 1, 8, 12), valor: 50.0),
        ],
      );

      expect(r.movimentos, hasLength(2));
      expect(r.novos, hasLength(2));
      expect(r.movimentos.every((m) => m.marcadoPorPadrao), isTrue);
    });

    test('mesmo valor no mesmo dia e provavel duplicata, e vem desmarcado',
        () async {
      final id = await lancamento(
        quando: DateTime(2026, 1, 6, 12),
        valor: 189.90,
        descricao: 'Mercado',
      );

      final r = await conciliarMovimentos(
        db,
        movimentos: [mov(data: DateTime(2026, 1, 6, 12), valor: 189.90)],
      );

      final item = r.movimentos.single;
      expect(item.classificacao, ClassificacaoMovimento.provavelDuplicata);
      expect(item.marcadoPorPadrao, isFalse);
      expect(item.idLancamentoParecido, id);
      expect(item.descricaoParecida, 'Mercado');
    });

    test('dentro da janela de tres dias ainda casa; no quarto dia nao',
        () async {
      // A compra no credito liquida uns dias depois do dia em que o usuario
      // anotou: sem a janela, a conciliacao nao acharia nada.
      await lancamento(quando: DateTime(2026, 1, 6, 12), valor: 100.0);

      final dentro = await conciliarMovimentos(
        db,
        movimentos: [mov(data: DateTime(2026, 1, 9, 12), valor: 100.0)],
      );
      expect(
        dentro.movimentos.single.classificacao,
        ClassificacaoMovimento.provavelDuplicata,
      );

      final fora = await conciliarMovimentos(
        db,
        movimentos: [mov(data: DateTime(2026, 1, 10, 12), valor: 100.0)],
      );
      expect(fora.movimentos.single.classificacao, ClassificacaoMovimento.novo);
    });

    test('valor diferente nao casa, mesmo no mesmo dia', () async {
      await lancamento(quando: DateTime(2026, 1, 6, 12), valor: 100.0);

      final r = await conciliarMovimentos(
        db,
        movimentos: [mov(data: DateTime(2026, 1, 6, 12), valor: 100.50)],
      );
      expect(r.movimentos.single.classificacao, ClassificacaoMovimento.novo);
    });

    test('receita nao casa com despesa de mesmo valor e dia', () async {
      await lancamento(
        quando: DateTime(2026, 1, 6, 12),
        valor: 500.0,
        tipoMovimento: 1,
      );

      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(
            data: DateTime(2026, 1, 6, 12),
            valor: 500.0,
            tipo: TipoMovimentoImportado.entrada,
          ),
        ],
      );
      expect(r.movimentos.single.classificacao, ClassificacaoMovimento.novo);
    });

    test('a descricao desempata entre dois candidatos iguais', () async {
      await lancamento(
        quando: DateTime(2026, 1, 6, 12),
        valor: 80.0,
        descricao: 'Farmacia',
      );
      final idPadaria = await lancamento(
        quando: DateTime(2026, 1, 6, 12),
        valor: 80.0,
        descricao: 'Padaria Sao Joao',
      );

      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(
            data: DateTime(2026, 1, 6, 12),
            valor: 80.0,
            descricao: 'COMPRA CARTAO PADARIA SAO JOAO',
          ),
        ],
      );
      expect(r.movimentos.single.idLancamentoParecido, idPadaria);
    });

    test('duas compras iguais no mesmo dia nao disputam o mesmo lancamento',
        () async {
      // Dois cafes de R\$ 8 acontecem. Com um unico lancamento digitado, um
      // dos dois movimentos e duplicata e o outro e novo de verdade.
      await lancamento(quando: DateTime(2026, 1, 6, 12), valor: 8.0);

      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(data: DateTime(2026, 1, 6, 12), valor: 8.0, descricao: 'CAFE'),
          mov(data: DateTime(2026, 1, 6, 12), valor: 8.0, descricao: 'CAFE'),
        ],
      );

      expect(r.duplicatas, hasLength(1));
      expect(r.novos, hasLength(1));
    });

    test('centavo de diferenca por representacao binaria ainda casa', () async {
      await lancamento(quando: DateTime(2026, 1, 6, 12), valor: 0.1 + 0.2);

      final r = await conciliarMovimentos(
        db,
        movimentos: [mov(data: DateTime(2026, 1, 6, 12), valor: 0.3)],
      );
      expect(
        r.movimentos.single.classificacao,
        ClassificacaoMovimento.provavelDuplicata,
      );
    });

    test('lancamento apagado pelo sync nao conta como duplicata', () async {
      final id = await lancamento(quando: DateTime(2026, 1, 6, 12), valor: 70.0);
      await db.update(
        'lancamentos',
        {'sync_excluido': 1},
        where: 'id = ?',
        whereArgs: [id],
      );

      final r = await conciliarMovimentos(
        db,
        movimentos: [mov(data: DateTime(2026, 1, 6, 12), valor: 70.0)],
      );
      expect(r.movimentos.single.classificacao, ClassificacaoMovimento.novo);
    });

    test('lista vazia nao consulta nada e devolve vazio', () async {
      final r = await conciliarMovimentos(db, movimentos: const []);
      expect(r.vazio, isTrue);
      expect(r.nadaNovo, isTrue);
    });
  });

  group('identificador do banco', () {
    test('id ja gravado antes volta como ja importado', () async {
      await lancamento(
        quando: DateTime(2026, 1, 6, 12),
        valor: 189.90,
        idExterno: 'FIT-1',
      );

      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(data: DateTime(2026, 1, 6, 12), valor: 189.90, idBanco: 'FIT-1'),
        ],
      );

      final item = r.movimentos.single;
      expect(item.classificacao, ClassificacaoMovimento.jaImportado);
      expect(item.marcadoPorPadrao, isFalse);
    });

    test('o id vence a semelhanca: mesmo id com valor editado ainda e o mesmo',
        () async {
      // O usuario corrigiu valor e descricao do lancamento depois de importar.
      // Sem o id, a reimportacao acharia que e movimento novo.
      await lancamento(
        quando: DateTime(2026, 3, 20, 12),
        valor: 1.0,
        descricao: 'outra coisa',
        idExterno: 'FIT-9',
      );

      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(data: DateTime(2026, 1, 6, 12), valor: 189.90, idBanco: 'FIT-9'),
        ],
      );
      expect(
        r.movimentos.single.classificacao,
        ClassificacaoMovimento.jaImportado,
      );
    });

    test('id repetido dentro do proprio arquivo entra uma vez so', () async {
      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(data: DateTime(2026, 1, 6, 12), valor: 10.0, idBanco: 'FIT-2'),
          mov(data: DateTime(2026, 1, 6, 12), valor: 10.0, idBanco: 'FIT-2'),
        ],
      );

      expect(r.novos, hasLength(1));
      expect(r.jaImportados, hasLength(1));
    });
  });

  group('gravacao', () {
    test('grava o aprovado com o id do banco, pago e com destino', () async {
      final r = await conciliarMovimentos(
        db,
        movimentos: [
          mov(data: DateTime(2026, 1, 6, 12), valor: 189.90, idBanco: 'FIT-3'),
        ],
        idConta: 7,
      );

      final gravados = await gravarMovimentosImportados(
        db,
        aprovados: r.movimentos.toList(),
        idConta: 7,
      );
      expect(gravados, 1);

      final linha = (await db.query('lancamentos')).single;
      expect(linha['valor'], closeTo(189.90, 0.001));
      expect(linha['descricao'], 'COMPRA MERCADO');
      expect(linha['id_externo'], 'FIT-3');
      expect(linha['id_conta'], 7);
      expect(linha['pago'], 1);
      expect(linha['tipo_movimento'], 1);
    });

    test('receita entra como receita', () async {
      await gravarMovimentosImportados(
        db,
        aprovados: [
          MovimentoConciliado(
            movimento: mov(
              data: DateTime(2026, 1, 8, 12),
              valor: 3500.0,
              descricao: 'SALARIO',
              tipo: TipoMovimentoImportado.entrada,
            ),
            classificacao: ClassificacaoMovimento.novo,
            categoriaSugerida: Categoria.outros,
          ),
        ],
      );

      final linha = (await db.query('lancamentos')).single;
      expect(linha['tipo_movimento'], 0);
      expect(linha['valor'], closeTo(3500.0, 0.001));
    });

    test('nada e gravado quando a lista de aprovados vem vazia', () async {
      final gravados = await gravarMovimentosImportados(
        db,
        aprovados: const [],
        idConta: 1,
      );
      expect(gravados, 0);
      expect(await quantosLancamentos(), 0);
    });
  });

  group('reimportar o mesmo arquivo', () {
    const ofx = '''
OFXHEADER:100
<OFX><BANKTRANLIST>
<STMTTRN><DTPOSTED>20260106<TRNAMT>-189.90<FITID>A1<MEMO>MERCADO SAO JOSE
<STMTTRN><DTPOSTED>20260108<TRNAMT>3500.00<FITID>A2<MEMO>SALARIO
<STMTTRN><DTPOSTED>20260109<TRNAMT>-50.00<FITID>A3<MEMO>PIX JOAO
</BANKTRANLIST></OFX>
''';

    test('a segunda importacao do mesmo OFX nao grava nada de novo', () async {
      // O criterio de pronto do recurso: o usuario importa o extrato de
      // janeiro, e no mes seguinte baixa um arquivo que cobre janeiro de novo.
      final primeira = await conciliarMovimentos(
        db,
        movimentos: lerExtrato('extrato.ofx', ofx),
        idConta: 3,
      );
      expect(primeira.novos, hasLength(3));

      await gravarMovimentosImportados(
        db,
        aprovados: primeira.novos.toList(),
        idConta: 3,
      );
      expect(await quantosLancamentos(), 3);

      final segunda = await conciliarMovimentos(
        db,
        movimentos: lerExtrato('extrato.ofx', ofx),
        idConta: 3,
      );
      expect(segunda.jaImportados, hasLength(3));
      expect(segunda.novos, isEmpty);
      expect(segunda.nadaNovo, isTrue);

      await gravarMovimentosImportados(
        db,
        aprovados: segunda.novos.toList(),
        idConta: 3,
      );
      expect(await quantosLancamentos(), 3);
    });

    test('um CSV sem identificador se defende por valor, data e descricao',
        () async {
      const csv = '''
Data;Historico;Valor
06/01/2026;COMPRA MERCADO SAO JOSE;-189,90
08/01/2026;SALARIO;3.500,00
''';
      final primeira = await conciliarMovimentos(
        db,
        movimentos: lerExtrato('extrato.csv', csv),
        idConta: 4,
      );
      await gravarMovimentosImportados(
        db,
        aprovados: primeira.novos.toList(),
        idConta: 4,
      );
      expect(await quantosLancamentos(), 2);

      final segunda = await conciliarMovimentos(
        db,
        movimentos: lerExtrato('extrato.csv', csv),
        idConta: 4,
      );
      // Sem identificador nao ha certeza, so suspeita -- e por isso as duas
      // linhas voltam desmarcadas, e nao descartadas.
      expect(segunda.duplicatas, hasLength(2));
      expect(segunda.novos, isEmpty);
    });
  });
}
