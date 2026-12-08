import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/data/models/conta_pagar.dart';
import 'package:vox_finance/ui/data/models/despesa_fixa.dart';
import 'package:vox_finance/ui/data/models/despesa_fixa_mes_resumo.dart';

DespesaFixa _fixa({double valor = 180}) => DespesaFixa(
  id: 1,
  descricao: 'Luz',
  valor: valor,
  diaVencimento: 10,
  formaPagamento: null,
  ativo: true,
  gerarAutomatico: true,
  criadoEm: DateTime(2026, 1, 1),
);

ContaPagar _conta({
  required double valor,
  double? previsto,
  bool pago = true,
}) => ContaPagar(
  id: 7,
  descricao: 'Luz',
  valor: valor,
  valorPrevisto: previsto,
  dataVencimento: DateTime(2026, 12, 10),
  pago: pago,
  grupoParcelas: 'FIXA_1_202612',
);

void main() {
  group('diferenca do mes', () {
    test('mes em aberto nao tem valor pago nem diferenca', () {
      final linha = DespesaFixaMesLinha(
        fixa: _fixa(),
        conta: _conta(valor: 180, previsto: 180, pago: false),
      );

      expect(linha.valorPagoMes, isNull);
      expect(linha.diferencaDoMes, isNull);
      expect(linha.valorPrevistoMes, 180);
    });

    test('pagou o previsto: nao ha diferenca a mostrar', () {
      final linha = DespesaFixaMesLinha(
        fixa: _fixa(),
        conta: _conta(valor: 180, previsto: 180),
      );

      expect(linha.valorPagoMes, 180);
      expect(linha.diferencaDoMes, isNull);
    });

    test('pagou mais que o previsto: diferenca positiva', () {
      final linha = DespesaFixaMesLinha(
        fixa: _fixa(),
        conta: _conta(valor: 192.4, previsto: 180),
      );

      expect(linha.diferencaDoMes, closeTo(12.4, 0.001));
    });

    test('pagou menos que o previsto: diferenca negativa', () {
      final linha = DespesaFixaMesLinha(
        fixa: _fixa(),
        conta: _conta(valor: 150, previsto: 180),
      );

      expect(linha.diferencaDoMes, closeTo(-30, 0.001));
    });

    test('resto de centavo nao vira juro', () {
      final linha = DespesaFixaMesLinha(
        fixa: _fixa(),
        conta: _conta(valor: 180.0000001, previsto: 180),
      );

      expect(linha.diferencaDoMes, isNull);
    });

    // O caso que motivou guardar o previsto na conta: o cadastro reajustou
    // depois que o mes foi pago. Se a comparacao usasse o cadastro, este mes
    // passaria a exibir R$ 20 de diferenca que nunca foram pagos.
    test('reajuste no cadastro nao reescreve o mes ja pago', () {
      final linha = DespesaFixaMesLinha(
        fixa: _fixa(valor: 200),
        conta: _conta(valor: 180, previsto: 180),
      );

      expect(linha.valorPrevistoMes, 180);
      expect(linha.diferencaDoMes, isNull);
    });

    test('conta anterior a v68 cai no valor da propria conta', () {
      final linha = DespesaFixaMesLinha(
        fixa: _fixa(valor: 200),
        conta: _conta(valor: 180, previsto: null),
      );

      expect(linha.valorPrevistoMes, 180);
      expect(linha.diferencaDoMes, isNull);
    });

    test('mes sem conta gerada usa o cadastro e nao tem pago', () {
      final linha = DespesaFixaMesLinha(fixa: _fixa(), conta: null);

      expect(linha.valorPrevistoMes, 180);
      expect(linha.valorPagoMes, isNull);
      expect(linha.diferencaDoMes, isNull);
    });
  });
}
