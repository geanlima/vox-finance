import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/service/importacao/csv_extrato_parser.dart';
import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';

/// Nao existe "o CSV do banco": separador, ordem das colunas, cabecalho e
/// coluna de saldo mudam de banco para banco. Cada grupo aqui e um formato
/// que aparece de verdade na mao do usuario.
void main() {
  group('valor monetario', () {
    test('le virgula decimal, ponto de milhar e o inverso', () {
      expect(lerValorMonetario('1.234,56'), closeTo(1234.56, 0.001));
      expect(lerValorMonetario('1,234.56'), closeTo(1234.56, 0.001));
      expect(lerValorMonetario('123,45'), closeTo(123.45, 0.001));
      expect(lerValorMonetario('123.45'), closeTo(123.45, 0.001));
      expect(lerValorMonetario('-89,90'), closeTo(-89.90, 0.001));
      expect(lerValorMonetario('R\$ 1.500,00'), closeTo(1500.00, 0.001));
    });

    test('tres casas depois do separador sao milhar, nao centavo', () {
      // `1.234` e mil duzentos e trinta e quatro reais, nao um e vinte e tres.
      expect(lerValorMonetario('1.234'), closeTo(1234.0, 0.001));
      expect(lerValorMonetario('12,500'), closeTo(12500.0, 0.001));
    });

    test('parenteses e sinal no fim tambem sao negativo', () {
      expect(lerValorMonetario('(250,00)'), closeTo(-250.0, 0.001));
      expect(lerValorMonetario('250,00-'), closeTo(-250.0, 0.001));
    });

    test('celula sem numero nenhum devolve nulo', () {
      expect(lerValorMonetario(''), isNull);
      expect(lerValorMonetario('   '), isNull);
      expect(lerValorMonetario('Valor'), isNull);
      expect(lerValorMonetario('R\$'), isNull);
    });
  });

  group('data de extrato', () {
    test('aceita os formatos que os bancos exportam', () {
      expect(lerDataExtrato('03/01/2026'), DateTime(2026, 1, 3, 12));
      expect(lerDataExtrato('03-01-2026'), DateTime(2026, 1, 3, 12));
      expect(lerDataExtrato('03.01.2026'), DateTime(2026, 1, 3, 12));
      expect(lerDataExtrato('2026-01-03'), DateTime(2026, 1, 3, 12));
      expect(lerDataExtrato('3/1/26'), DateTime(2026, 1, 3, 12));
    });

    test('dia vem primeiro quando ha ambiguidade', () {
      // No Brasil 01/02 e 1 de fevereiro, nao 2 de janeiro.
      expect(lerDataExtrato('01/02/2026'), DateTime(2026, 2, 1, 12));
    });

    test('o que nao e data devolve nulo -- e isso separa dado de cabecalho', () {
      expect(lerDataExtrato('Data'), isNull);
      expect(lerDataExtrato(''), isNull);
      expect(lerDataExtrato('31/02/2026'), isNull);
      expect(lerDataExtrato('00/01/2026'), isNull);
      expect(lerDataExtrato('Extrato de conta corrente'), isNull);
    });
  });

  group('formato com ponto e virgula e coluna de saldo (Itau, Bradesco)', () {
    const csv = '''
Extrato Conta Corrente
Agencia: 1234 Conta: 56789-0

Data;Historico;Valor;Saldo
05/01/2026;SALDO ANTERIOR;0,00;2.500,00
06/01/2026;COMPRA DEBITO MERCADO SAO JOSE;-189,90;2.310,10
08/01/2026;SALARIO EMPRESA XYZ;3.500,00;5.810,10
09/01/2026;PIX ENVIADO JOAO;-50,00;5.760,10
''';

    test('le as tres linhas de movimento e ignora titulo e cabecalho', () {
      final movs = lerCsvExtrato(csv);

      expect(movs, hasLength(3));
      expect(movs[0].data, DateTime(2026, 1, 6, 12));
      expect(movs[0].descricao, 'COMPRA DEBITO MERCADO SAO JOSE');
      expect(movs[0].valor, closeTo(189.90, 0.001));
      expect(movs[0].tipo, TipoMovimentoImportado.saida);
      expect(movs[1].tipo, TipoMovimentoImportado.entrada);
      expect(movs[1].valor, closeTo(3500.00, 0.001));
    });

    test('le a coluna Valor, e nunca a de Saldo', () {
      // Importar saldo criaria um lancamento do tamanho da conta inteira.
      final movs = lerCsvExtrato(csv);
      expect(movs.map((m) => m.valor), isNot(contains(closeTo(2310.10, 0.1))));
      expect(movs.every((m) => m.valor < 4000), isTrue);
    });

    test('linha de saldo anterior nao vira movimento', () {
      final movs = lerCsvExtrato(csv);
      expect(
        movs.any((m) => m.descricao.toUpperCase().contains('SALDO')),
        isFalse,
      );
    });
  });

  group('formato com virgula e identificador (Nubank)', () {
    const csv = '''
Data,Valor,Identificador,Descricao
2026-01-06,-189.90,6512a1f0-0001-4000-8000-000000000001,Mercado Sao Jose
2026-01-08,3500.00,6512a1f0-0002-4000-8000-000000000002,Transferencia recebida
''';

    test('o separador virgula e descoberto e o identificador e guardado', () {
      final movs = lerCsvExtrato(csv);

      expect(movs, hasLength(2));
      expect(movs[0].data, DateTime(2026, 1, 6, 12));
      expect(movs[0].descricao, 'Mercado Sao Jose');
      expect(movs[0].valor, closeTo(189.90, 0.001));
      expect(movs[0].idBanco, '6512a1f0-0001-4000-8000-000000000001');
      expect(movs[1].tipo, TipoMovimentoImportado.entrada);
    });
  });

  group('arquivo torto', () {
    test('vazio, so cabecalho ou so titulo devolve lista vazia', () {
      expect(lerCsvExtrato(''), isEmpty);
      expect(lerCsvExtrato('   \n\n  '), isEmpty);
      expect(lerCsvExtrato('Data;Historico;Valor'), isEmpty);
      expect(lerCsvExtrato('Extrato do mes de janeiro'), isEmpty);
    });

    test('sem cabecalho, a linha e lida pelo que cada celula e', () {
      const csv = '''
06/01/2026;COMPRA MERCADO;-189,90
08/01/2026;SALARIO;3.500,00
''';
      final movs = lerCsvExtrato(csv);

      expect(movs, hasLength(2));
      expect(movs[0].descricao, 'COMPRA MERCADO');
      expect(movs[0].valor, closeTo(189.90, 0.001));
      expect(movs[1].valor, closeTo(3500.00, 0.001));
    });

    test('sem cabecalho, prefere a celula com centavos a de documento', () {
      // `123456` e numero de documento e nao pode ser lido como R$ 123.456.
      const csv = '06/01/2026;123456;COMPRA MERCADO;-189,90;2.310,10';
      final movs = lerCsvExtrato(csv);

      expect(movs.single.valor, closeTo(189.90, 0.001));
      expect(movs.single.descricao, 'COMPRA MERCADO');
    });

    test('separador dentro de aspas nao quebra a linha', () {
      const csv = '''
Data;Historico;Valor
06/01/2026;"PAGAMENTO FORNECEDOR, LTDA";-189,90
''';
      final movs = lerCsvExtrato(csv);

      expect(movs.single.descricao, 'PAGAMENTO FORNECEDOR, LTDA');
      expect(movs.single.valor, closeTo(189.90, 0.001));
    });

    test('linha com coluna faltando ou sobrando nao derruba as outras', () {
      const csv = '''
Data;Historico;Valor
06/01/2026;COMPRA BOA;-10,00
06/01/2026
;;
nao e linha de extrato nenhuma
08/01/2026;OUTRA BOA;-20,00;99;extra
''';
      final movs = lerCsvExtrato(csv);

      expect(movs.map((m) => m.descricao), ['COMPRA BOA', 'OUTRA BOA']);
    });

    test('data invalida no meio do arquivo e so aquela linha perdida', () {
      const csv = '''
Data;Historico;Valor
31/02/2026;DATA QUE NAO EXISTE;-10,00
08/01/2026;BOA;-20,00
''';
      final movs = lerCsvExtrato(csv);
      expect(movs.map((m) => m.descricao), ['BOA']);
    });

    test('BOM do UTF-8 na primeira celula nao estraga o cabecalho', () {
      const csv = '﻿Data;Historico;Valor\n06/01/2026;COMPRA;-10,00';
      expect(lerCsvExtrato(csv), hasLength(1));
    });

    test('quebra de linha do Windows e do Mac antigo', () {
      expect(
        lerCsvExtrato('Data;Historico;Valor\r\n06/01/2026;A;-10,00\r\n'),
        hasLength(1),
      );
      expect(
        lerCsvExtrato('Data;Historico;Valor\r06/01/2026;A;-10,00'),
        hasLength(1),
      );
    });

    test('valor zero nao vira lancamento', () {
      const csv = 'Data;Historico;Valor\n06/01/2026;AJUSTE;0,00';
      expect(lerCsvExtrato(csv), isEmpty);
    });

    test('sem descricao alguma ganha um rotulo em vez de ficar vazia', () {
      const csv = 'Data;Historico;Valor\n06/01/2026;;-10,00';
      expect(lerCsvExtrato(csv).single.descricao, 'Movimento importado');
    });

    test('tabulacao como separador tambem e reconhecida', () {
      const csv = 'Data\tHistorico\tValor\n06/01/2026\tCOMPRA\t-10,00';
      final movs = lerCsvExtrato(csv);
      expect(movs.single.descricao, 'COMPRA');
      expect(movs.single.valor, closeTo(10.0, 0.001));
    });
  });
}
