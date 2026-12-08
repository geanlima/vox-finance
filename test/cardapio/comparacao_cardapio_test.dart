import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';
import 'package:vox_finance/ui/core/service/cardapio/comparacao_cardapio.dart';

/// Esta comparação decide o que sobrescreve preço que o usuário já conferiu à
/// mão. Errar aqui é perder correção manual em silêncio, que é pior que não
/// importar nada.
void main() {
  ItemCardapio item(String nome, double preco) =>
      ItemCardapio(nome: nome, preco: preco);

  group('comparacao com o catalogo', () {
    test('catalogo vazio: tudo e novo', () {
      final c = compararComCatalogo([item('Cerveja', 10)], const {});

      expect(c.novos.map((e) => e.nome), ['Cerveja']);
      expect(c.precosMudados, isEmpty);
      expect(c.iguais, isEmpty);
      expect(c.naoVeioNaFoto, isEmpty);
      expect(c.quantasMudancas, 1);
      expect(c.semMudancas, isFalse);
    });

    test('mesmo preco nao e mudanca', () {
      final c = compararComCatalogo([item('Cerveja', 10)], {'cerveja': 10.0});

      expect(c.iguais.map((e) => e.nome), ['Cerveja']);
      expect(c.semMudancas, isTrue);
    });

    test('preco diferente vira mudanca, com o anterior a mostra', () {
      final c = compararComCatalogo([item('Cerveja', 12)], {'cerveja': 10.0});

      expect(c.precosMudados, hasLength(1));
      expect(c.precosMudados.first.precoAnterior, 10.0);
      expect(c.precosMudados.first.preco, 12.0);
      expect(c.precosMudados.first.mudaAlgo, isTrue);
    });

    test('um centavo e ruido do OCR, nao mudanca de preco', () {
      final c = compararComCatalogo(
        [item('Cerveja', 10.009)],
        {'cerveja': 10.0},
      );

      expect(c.precosMudados, isEmpty);
      expect(c.iguais, hasLength(1));
    });

    test('caixa e espaco nao criam produto duplicado', () {
      final c = compararComCatalogo(
        [item('  CERVEJA Lata ', 10)],
        {'cerveja lata': 10.0},
      );

      expect(c.novos, isEmpty);
      expect(c.iguais, hasLength(1));
    });

    test('o que esta no catalogo e nao veio na foto e listado, sem acao', () {
      final c = compararComCatalogo(
        [item('Cerveja', 10)],
        {'cerveja': 10.0, 'camarao': 55.0},
      );

      expect(c.naoVeioNaFoto.map((e) => e.nome), ['camarao']);
      expect(c.naoVeioNaFoto.first.mudaAlgo, isFalse);
      expect(c.quantasMudancas, 0);
    });

    test('nome repetido na mesma foto: vale o ultimo, como na gravacao', () {
      final c = compararComCatalogo(
        [item('Cerveja', 8), item('Cerveja', 12)],
        const {},
      );

      expect(c.novos, hasLength(1));
      expect(c.novos.first.preco, 12.0);
    });

    test('mudancas vem antes do que nao mudou', () {
      final c = compararComCatalogo(
        [item('Igual', 10), item('Nova', 20), item('Mudou', 31)],
        {'igual': 10.0, 'mudou': 30.0},
      );

      expect(c.lidos.map((e) => e.nome), ['Nova', 'Mudou', 'Igual']);
    });

    test('paraGravar leva o nome lido e o preco novo', () {
      final c = compararComCatalogo([item('Cerveja', 12)], {'cerveja': 10.0});
      final gravar = c.precosMudados.first.paraGravar;

      expect(gravar.nome, 'Cerveja');
      expect(gravar.preco, 12.0);
    });
  });
}
