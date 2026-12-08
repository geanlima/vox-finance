import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';

void main() {
  group('preço na mesma linha do nome', () {
    test('lê nome e preço separados por espaço', () {
      final itens = extrairItensCardapio('Mussarela 45,00');

      expect(itens, [const ItemCardapio(nome: 'Mussarela', preco: 45)]);
    });

    test('ignora o pontilhado que liga nome e preço', () {
      final itens = extrairItensCardapio('Calabresa ......... 48,50');

      expect(itens.single.nome, 'Calabresa');
      expect(itens.single.preco, 48.5);
    });

    test('aceita R\$ antes do preço e não deixa ele no nome', () {
      final itens = extrairItensCardapio('Refrigerante lata R\$ 7,00');

      expect(itens.single.nome, 'Refrigerante lata');
      expect(itens.single.preco, 7);
    });

    test('ponto como separador decimal', () {
      final itens = extrairItensCardapio('Suco natural 12.00');

      expect(itens.single.preco, 12);
    });

    test('ponto como separador de milhar', () {
      final itens = extrairItensCardapio('Rodizio para 10 pessoas 1.250,00');

      expect(itens.single.preco, 1250);
    });
  });

  group('preço na linha de baixo', () {
    test('casa o preço com o nome imediatamente anterior', () {
      final itens = extrairItensCardapio('Portuguesa\n52,00');

      expect(itens, [const ItemCardapio(nome: 'Portuguesa', preco: 52)]);
    });

    test('cabeçalho de seção não rouba o preço do item', () {
      final itens = extrairItensCardapio('BEBIDAS\nRefrigerante\n7,00');

      expect(itens.single.nome, 'Refrigerante');
    });

    test('fica com o nome e descarta a descrição que vem depois dele', () {
      final itens = extrairItensCardapio(
        'Pizza Portuguesa\npresunto, ovo e cebola\n52,00',
      );

      expect(itens.single.nome, 'Pizza Portuguesa');
    });

    test('nome em maiúsculas sozinho continua valendo como item', () {
      final itens = extrairItensCardapio('MUSSARELA\n45,00');

      expect(itens.single.nome, 'MUSSARELA');
    });

    test('nome sem preço nenhum não vira item', () {
      final itens = extrairItensCardapio('SOBREMESAS\nPudim da casa');

      expect(itens, isEmpty);
    });

    test('nome pendente não escorrega para o preço do item seguinte', () {
      final itens = extrairItensCardapio(
        'PIZZAS\nMussarela 45,00\n48,00',
      );

      // A segunda linha de preço não tem nome próprio nem nome pendente:
      // sobra apenas o item completo.
      expect(itens, [const ItemCardapio(nome: 'Mussarela', preco: 45)]);
    });
  });

  group('duas colunas na mesma linha', () {
    test('separa dois itens que o OCR colou', () {
      final itens = extrairItensCardapio('Mussarela 45,00 Calabresa 48,00');

      expect(itens, [
        const ItemCardapio(nome: 'Mussarela', preco: 45),
        const ItemCardapio(nome: 'Calabresa', preco: 48),
      ]);
    });

    test('sobra depois do último preço vale como nome da linha seguinte', () {
      final itens = extrairItensCardapio(
        'Mussarela 45,00 Calabresa 48,00 Portuguesa\n52,00',
      );

      expect(itens.last, const ItemCardapio(nome: 'Portuguesa', preco: 52));
    });
  });

  group('o que não é preço', () {
    test('número inteiro sem R\$ não é preço', () {
      final itens = extrairItensCardapio('Pizza serve 2');

      expect(itens, isEmpty);
    });

    test('número inteiro com R\$ é preço', () {
      final itens = extrairItensCardapio('Cerveja long neck R\$ 12');

      expect(itens.single.preco, 12);
    });

    test('medida colada no número não é preço', () {
      final itens = extrairItensCardapio('Agua mineral 500ml');

      expect(itens, isEmpty);
    });

    test('valor fora da faixa de preço é descartado', () {
      final itens = extrairItensCardapio('Rua das Flores 99999,00');

      expect(itens, isEmpty);
    });
  });

  group('linhas de nota fiscal', () {
    test('total da conta não entra como produto', () {
      final itens = extrairItensCardapio('Mussarela 45,00\nTOTAL 45,00');

      expect(itens, [const ItemCardapio(nome: 'Mussarela', preco: 45)]);
    });

    test('CNPJ no rodapé não entra como produto', () {
      final itens = extrairItensCardapio('CNPJ 12.345,00');

      expect(itens, isEmpty);
    });
  });

  group('higiene da lista', () {
    test('item repetido aparece uma vez só', () {
      final itens = extrairItensCardapio(
        'Refrigerante 7,00\nRefrigerante 7,00',
      );

      expect(itens, hasLength(1));
    });

    test('nome muito longo é cortado', () {
      final itens = extrairItensCardapio(
        '${'Pizza especialissima da casa com tudo dentro e mais um pouco'} '
        'de borda recheada 60,00',
      );

      expect(itens.single.nome.length, lessThanOrEqualTo(60));
    });

    test('texto vazio devolve lista vazia', () {
      expect(extrairItensCardapio(''), isEmpty);
      expect(extrairItensCardapio('   \n  \n '), isEmpty);
    });
  });

  group('cardápio inteiro', () {
    test('lê um cardápio de pizzaria como o OCR entrega', () {
      const texto = '''
PIZZARIA DO JOAO
Rua das Flores, 120

PIZZAS
Mussarela ............ 45,00
Calabresa ............ 48,50
Pizza Portuguesa
presunto, ovo, cebola e azeitona
R\$ 52,00
Quatro queijos
58,00

BEBIDAS
Refrigerante lata 7,00
Agua mineral 500ml 5,00
Cerveja long neck R\$ 12
''';

      final itens = extrairItensCardapio(texto);

      expect(itens.map((e) => e.nome), [
        'Mussarela',
        'Calabresa',
        'Pizza Portuguesa',
        'Quatro queijos',
        'Refrigerante lata',
        'Agua mineral 500ml',
        'Cerveja long neck',
      ]);
      expect(itens.map((e) => e.preco), [45, 48.5, 52, 58, 7, 5, 12]);
    });
  });

  group('cacos que o OCR produz', () {
    test('R\$ lido como RS nao vira nome de item', () {
      // Visto num cardapio de verdade: o OCR quebrou `R$ 40,00` e entregou
      // `RS` numa linha e o numero na outra, e `RS` entrava no catalogo.
      expect(extrairItensCardapio('RS 40,00'), isEmpty);
      expect(extrairItensCardapio('QS 7,00'), isEmpty);
      expect(extrairItensCardapio('N\$ 12,00'), isEmpty);
    });

    test('duas letras soltas nao sao nome de prato', () {
      expect(extrairItensCardapio('OS 40,00'), isEmpty);
      expect(extrairItensCardapio('AS 80,00'), isEmpty);
    });

    test('nome curto de verdade continua passando', () {
      expect(
        extrairItensCardapio('Gin 35,00'),
        [const ItemCardapio(nome: 'Gin', preco: 35)],
      );
    });

    test('RS no meio da palavra nao e apagado', () {
      expect(
        extrairItensCardapio('ARROZ BRANCO 12,00').single.nome,
        'ARROZ BRANCO',
      );
    });

    test('o caco nao rouba o preco do item que esta acima', () {
      // `MUSSARELA` na linha de cima, `RS` sozinho no meio: o preco tem de
      // casar com o nome de verdade, nao com o caco.
      final itens = extrairItensCardapio('MUSSARELA\nRS\n45,00');

      expect(itens, [const ItemCardapio(nome: 'MUSSARELA', preco: 45)]);
    });
  });
}
