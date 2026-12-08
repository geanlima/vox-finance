import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';
import 'package:vox_finance/ui/core/service/importacao/ofx_parser.dart';

/// Extrato de banco chega torto com frequencia -- download pela metade, tag
/// que nao fecha, data com fuso colado, `&` cru no nome do estabelecimento.
/// Estes testes fixam as duas metades: o que o leitor precisa entender e o que
/// ele precisa jogar fora sem derrubar o resto do arquivo.
void main() {
  group('OFX 1.x (SGML, tags sem fechar)', () {
    const ofx = '''
OFXHEADER:100
DATA:OFXSGML
VERSION:102

<OFX>
<BANKMSGSRSV1>
<STMTTRNRS>
<STMTRS>
<CURDEF>BRL
<BANKTRANLIST>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20260103120000[-3:BRT]
<TRNAMT>-89.90
<FITID>202601030001
<MEMO>COMPRA CARTAO PADARIA SAO JOAO
<STMTTRN>
<TRNTYPE>CREDIT
<DTPOSTED>20260105
<TRNAMT>3500.00
<FITID>202601050002
<MEMO>SALARIO
</BANKTRANLIST>
</STMTRS>
</STMTTRNRS>
</BANKMSGSRSV1>
</OFX>
''';

    test('le as duas transacoes com data, valor, descricao e id', () {
      final movs = lerOfx(ofx);

      expect(movs, hasLength(2));
      expect(movs[0].data, DateTime(2026, 1, 3, 12));
      expect(movs[0].valor, 89.90);
      expect(movs[0].tipo, TipoMovimentoImportado.saida);
      expect(movs[0].descricao, 'COMPRA CARTAO PADARIA SAO JOAO');
      expect(movs[0].idBanco, '202601030001');

      expect(movs[1].valor, 3500.00);
      expect(movs[1].tipo, TipoMovimentoImportado.entrada);
      expect(movs[1].idBanco, '202601050002');
    });

    test('o valor volta sempre positivo, com o sinal no tipo', () {
      final movs = lerOfx(ofx);
      expect(movs.every((m) => m.valor > 0), isTrue);
      expect(movs[0].valorComSinal, -89.90);
    });
  });

  group('OFX 2.x (XML, tags fechadas)', () {
    test('le o mesmo conteudo com as tags fechando', () {
      const ofx = '''
<?xml version="1.0" encoding="UTF-8"?>
<?OFX OFXHEADER="200" VERSION="211"?>
<OFX>
  <CREDITCARDMSGSRSV1>
    <CCSTMTTRNRS>
      <CCSTMTRS>
        <BANKTRANLIST>
          <STMTTRN>
            <TRNTYPE>DEBIT</TRNTYPE>
            <DTPOSTED>20260210000000[-03:EST]</DTPOSTED>
            <TRNAMT>-45.50</TRNAMT>
            <FITID>ABC-123</FITID>
            <NAME>POSTO IPIRANGA</NAME>
          </STMTTRN>
        </BANKTRANLIST>
      </CCSTMTRS>
    </CCSTMTTRNRS>
  </CREDITCARDMSGSRSV1>
</OFX>
''';
      final movs = lerOfx(ofx);

      expect(movs, hasLength(1));
      expect(movs.single.data, DateTime(2026, 2, 10, 12));
      expect(movs.single.valor, 45.50);
      expect(movs.single.descricao, 'POSTO IPIRANGA');
      expect(movs.single.idBanco, 'ABC-123');
    });
  });

  group('arquivo torto', () {
    test('arquivo vazio ou de outro formato devolve lista vazia', () {
      expect(lerOfx(''), isEmpty);
      expect(lerOfx('   \n  '), isEmpty);
      expect(lerOfx('isto nao e um ofx'), isEmpty);
      expect(lerOfx('{"json":true}'), isEmpty);
    });

    test('download cortado no meio aproveita o que ja deu para ler', () {
      const cortado = '''
<OFX><BANKTRANLIST>
<STMTTRN>
<DTPOSTED>20260301
<TRNAMT>-10.00
<FITID>1
<MEMO>FARMACIA
<STMTTRN>
<DTPOSTED>20260302
<TRNAMT>-20.00
''';
      final movs = lerOfx(cortado);

      // A segunda nao fechou e tambem nao tem descricao, mas tem data e valor:
      // e importavel, e perde-la seria pior do que mostra-la na conferencia.
      expect(movs, hasLength(2));
      expect(movs[0].descricao, 'FARMACIA');
      expect(movs[1].valor, 20.00);
      expect(movs[1].idBanco, isNull);
    });

    test('transacao sem data ou sem valor e descartada, nao derruba as outras', () {
      const ofx = '''
<OFX>
<STMTTRN><DTPOSTED>20260301<TRNAMT>-10.00<FITID>1<MEMO>BOA</STMTTRN>
<STMTTRN><TRNAMT>-99.00<FITID>2<MEMO>SEM DATA</STMTTRN>
<STMTTRN><DTPOSTED>20260302<FITID>3<MEMO>SEM VALOR</STMTTRN>
<STMTTRN><DTPOSTED>20260303<TRNAMT>-30.00<FITID>4<MEMO>BOA TAMBEM</STMTTRN>
</OFX>
''';
      final movs = lerOfx(ofx);

      expect(movs.map((m) => m.descricao), ['BOA', 'BOA TAMBEM']);
    });

    test('data impossivel e recusada em vez de virar outro mes', () {
      // Sem a checagem, 31/02 viraria 2 de marco e o movimento apareceria num
      // mes em que nao existiu.
      expect(lerDataOfx('20260231'), isNull);
      expect(lerDataOfx('20261301'), isNull);
      expect(lerDataOfx('2026'), isNull);
      expect(lerDataOfx(''), isNull);
      // 2026 nao e bissexto: 29/02 nao existe e nao deve ser aceito.
      expect(lerDataOfx('20260229'), isNull);
      expect(lerDataOfx('20240229'), DateTime(2024, 2, 29, 12));
    });

    test('valor zero nao vira lancamento', () {
      const ofx = '<OFX><STMTTRN><DTPOSTED>20260301<TRNAMT>0.00<FITID>1'
          '<MEMO>ABERTURA</STMTTRN></OFX>';
      expect(lerOfx(ofx), isEmpty);
    });

    test('FITID de zeros ou literal nao conta como identificador', () {
      // Aceitar isso faria todos os movimentos parecerem o mesmo, e a segunda
      // importacao descartaria o arquivo inteiro como ja importado.
      const ofx = '''
<OFX>
<STMTTRN><DTPOSTED>20260301<TRNAMT>-10.00<FITID>000000<MEMO>A</STMTTRN>
<STMTTRN><DTPOSTED>20260302<TRNAMT>-20.00<FITID>NULL<MEMO>B</STMTTRN>
<STMTTRN><DTPOSTED>20260303<TRNAMT>-30.00<MEMO>C</STMTTRN>
</OFX>
''';
      final movs = lerOfx(ofx);
      expect(movs, hasLength(3));
      expect(movs.every((m) => m.idBanco == null), isTrue);
    });

    test('entidade XML no meio da descricao volta desescapada', () {
      const ofx = '<OFX><STMTTRN><DTPOSTED>20260301<TRNAMT>-10.00'
          '<MEMO>CASA &amp; CIA</STMTTRN></OFX>';
      expect(lerOfx(ofx).single.descricao, 'CASA & CIA');
    });

    test('MEMO e NAME diferentes se juntam, iguais nao se repetem', () {
      const ofx = '''
<OFX>
<STMTTRN><DTPOSTED>20260301<TRNAMT>-10.00
<MEMO>COMPRA DEBITO<NAME>MERCADO SAO JOSE</STMTTRN>
<STMTTRN><DTPOSTED>20260302<TRNAMT>-20.00
<MEMO>MERCADO SAO JOSE<NAME>MERCADO SAO JOSE</STMTTRN>
</OFX>
''';
      final movs = lerOfx(ofx);
      expect(movs[0].descricao, 'COMPRA DEBITO - MERCADO SAO JOSE');
      expect(movs[1].descricao, 'MERCADO SAO JOSE');
    });

    test('sem descricao alguma sobra o tipo, e depois um rotulo', () {
      const ofx = '''
<OFX>
<STMTTRN><DTPOSTED>20260301<TRNAMT>-10.00<TRNTYPE>FEE</STMTTRN>
<STMTTRN><DTPOSTED>20260302<TRNAMT>-20.00</STMTTRN>
</OFX>
''';
      final movs = lerOfx(ofx);
      expect(movs[0].descricao, 'FEE');
      expect(movs[1].descricao, 'Movimento importado');
    });

    test('OFX com valor em formato brasileiro ainda e lido', () {
      // Nao e o padrao, mas ha exportador nacional que escreve assim; recusar
      // o arquivo inteiro por causa disso seria pior.
      const ofx = '<OFX><STMTTRN><DTPOSTED>20260301<TRNAMT>-1.234,56'
          '<MEMO>ALUGUEL</STMTTRN></OFX>';
      expect(lerOfx(ofx).single.valor, closeTo(1234.56, 0.001));
    });
  });
}
