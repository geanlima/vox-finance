import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/service/mesa/conta_mesa.dart';
import 'package:vox_finance/ui/data/models/consumo_item.dart';

ConsumoItem item(String nome, double preco, [double qtd = 1]) => ConsumoItem(
  nome: nome,
  precoUnitario: preco,
  quantidade: qtd,
  criadoEm: DateTime(2026, 12, 7),
);

void main() {
  group('conta da mesa', () {
    test('mesa vazia nao deve nada', () {
      final conta = calcularConta(const []);

      expect(conta.subtotal, 0);
      expect(conta.total, 0);
      expect(conta.porPessoa, 0);
      expect(conta.pessoas, 1);
      expect(conta.dividida, isFalse);
    });

    test('soma os itens pela quantidade', () {
      final conta = calcularConta([
        item('Cerveja', 10.0, 3),
        item('Porcao de camarao', 55.0),
      ]);

      expect(conta.subtotal, 85.0);
      expect(conta.total, 85.0);
      expect(conta.temServico, isFalse);
    });

    test('taxa de servico entra como percentual', () {
      final conta = calcularConta([item('Cerveja', 100.0)], taxaServico: 10);

      expect(conta.subtotal, 100.0);
      expect(conta.servico, 10.0);
      expect(conta.total, 110.0);
      expect(conta.temServico, isTrue);
    });

    test('divide o total, com a taxa dentro', () {
      final conta = calcularConta(
        [item('Cerveja', 100.0)],
        taxaServico: 10,
        pessoas: 4,
      );

      expect(conta.total, 110.0);
      expect(conta.porPessoa, 27.5);
      expect(conta.dividida, isTrue);
    });

    test('divisao que nao fecha arredonda ao centavo', () {
      final conta = calcularConta([item('Conta', 100.0)], pessoas: 3);

      expect(conta.porPessoa, 33.33);
    });

    test('centavos de ponto flutuante nao vazam para o total', () {
      final conta = calcularConta([item('A', 0.1), item('B', 0.2)]);

      expect(conta.subtotal, 0.3);
    });

    test('pessoas abaixo de um volta a ser um', () {
      final conta = calcularConta([item('Cerveja', 50.0)], pessoas: 0);

      expect(conta.pessoas, 1);
      expect(conta.porPessoa, 50.0);
    });

    test('taxa negativa e ignorada', () {
      final conta = calcularConta([item('Cerveja', 50.0)], taxaServico: -10);

      expect(conta.servico, 0);
      expect(conta.total, 50.0);
    });

    test('quantidade fracionada vale, para porcao dividida', () {
      final conta = calcularConta([item('Porcao', 60.0, 0.5)]);

      expect(conta.subtotal, 30.0);
    });
  });
}
