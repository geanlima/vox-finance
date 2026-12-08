import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/service/importacao/leitor_extrato.dart';
import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';

/// A porta de entrada da leitura: escolher o leitor pelo nome do arquivo e
/// corrigir a direcao do dinheiro quando o destino e cartao.
void main() {
  group('formato pelo nome do arquivo', () {
    test('reconhece as extensoes que os bancos usam', () {
      expect(formatoPorNome('extrato.ofx'), FormatoExtrato.ofx);
      expect(formatoPorNome('EXTRATO.OFX'), FormatoExtrato.ofx);
      // `.qfx` e o nome que o Quicken usa, e banco brasileiro exporta assim
      // sem avisar que o conteudo e o mesmo OFX.
      expect(formatoPorNome('fatura.qfx'), FormatoExtrato.ofx);
      expect(formatoPorNome('extrato.csv'), FormatoExtrato.csv);
      expect(formatoPorNome('extrato.txt'), FormatoExtrato.csv);
      expect(formatoPorNome('comprovante.pdf'), isNull);
      expect(formatoPorNome('extrato'), isNull);
    });
  });

  group('leitura pelo conteudo quando a extensao nao diz nada', () {
    test('acha o OFX pela marca de transacao', () {
      const ofx = '<OFX><STMTTRN><DTPOSTED>20260301<TRNAMT>-10.00'
          '<MEMO>FARMACIA</STMTTRN></OFX>';
      final movs = lerExtrato('download', ofx);
      expect(movs.single.descricao, 'FARMACIA');
    });

    test('cai para CSV quando nao ha marca de OFX', () {
      const csv = 'Data;Historico;Valor\n06/01/2026;COMPRA;-10,00';
      expect(lerExtrato('download', csv).single.valor, closeTo(10.0, 0.001));
    });

    test('a extensao vence o conteudo quando ela existe', () {
      const csv = 'Data;Historico;Valor\n06/01/2026;COMPRA;-10,00';
      expect(lerExtrato('extrato.csv', csv), hasLength(1));
    });
  });

  group('fatura de cartao', () {
    test('arquivo sem sinal algum vira tudo saida', () {
      // Numa fatura a compra vem positiva: a fatura e a lista do que voce
      // deve. Lido ao pe da letra, um mes de compras entraria como receita e o
      // usuario veria o saldo subir ao importar a fatura.
      const csv = '''
Data,Valor,Descricao
2026-01-06,189.90,Mercado
2026-01-08,45.50,Posto
''';
      final lido = lerExtrato('fatura.csv', csv);
      expect(lido.every((m) => !m.ehSaida), isTrue);

      final fatura = interpretarComoFatura(lido);
      expect(fatura.every((m) => m.ehSaida), isTrue);
      expect(fatura[0].valor, closeTo(189.90, 0.001));
      expect(fatura[0].descricao, 'Mercado');
    });

    test('arquivo que usa sinal nao e mexido', () {
      // Havendo negativo, o arquivo usa sinal de verdade e o negativo e
      // estorno ou pagamento da fatura.
      const csv = '''
Data,Valor,Descricao
2026-01-06,-189.90,Mercado
2026-01-10,50.00,Estorno
''';
      final fatura = interpretarComoFatura(lerExtrato('fatura.csv', csv));
      expect(fatura[0].tipo, TipoMovimentoImportado.saida);
      expect(fatura[1].tipo, TipoMovimentoImportado.entrada);
    });

    test('o identificador do banco sobrevive a correcao de direcao', () {
      const ofx = '<OFX><STMTTRN><DTPOSTED>20260301<TRNAMT>10.00<FITID>Z9'
          '<MEMO>COMPRA</STMTTRN></OFX>';
      final fatura = interpretarComoFatura(lerExtrato('fatura.ofx', ofx));
      expect(fatura.single.idBanco, 'Z9');
      expect(fatura.single.ehSaida, isTrue);
    });

    test('lista vazia continua vazia', () {
      expect(interpretarComoFatura(const []), isEmpty);
    });
  });
}
