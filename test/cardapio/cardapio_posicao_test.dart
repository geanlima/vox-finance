import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';

/// Monta uma linha reconhecida como o ML Kit devolveria.
LinhaReconhecida _linha(
  String texto, {
  required double x,
  required double y,
  double largura = 200,
  double altura = 20,
}) {
  return LinhaReconhecida(
    texto: texto,
    esquerda: x,
    topo: y,
    direita: x + largura,
    base: y + altura,
  );
}

void main() {
  group('nome e preço em colunas separadas', () {
    test('casa o preço com o nome na mesma altura, à esquerda', () {
      final itens = extrairItensCardapioPorPosicao([
        _linha('CARANGUEJO NATURAL', x: 460, y: 100, largura: 220),
        _linha('CARANGUEJO A DELICIA', x: 460, y: 130, largura: 240),
        _linha('R\$ 35,00', x: 760, y: 100, largura: 80),
        _linha('R\$ 50,00', x: 760, y: 130, largura: 80),
      ]);

      expect(itens, [
        const ItemCardapio(nome: 'CARANGUEJO NATURAL', preco: 35),
        const ItemCardapio(nome: 'CARANGUEJO A DELICIA', preco: 50),
      ]);
    });

    test('o preço da coluna da direita não pega o nome da esquerda', () {
      final itens = extrairItensCardapioPorPosicao([
        // coluna esquerda: nome e preço
        _linha('CAVALA (POSTA)', x: 40, y: 100, largura: 180),
        _linha('R\$ 80,00', x: 350, y: 100, largura: 80),
        // coluna direita, mesma altura
        _linha('CARANGUEJO NATURAL', x: 460, y: 100, largura: 220),
        _linha('R\$ 35,00', x: 760, y: 100, largura: 80),
      ]);

      expect(itens, [
        const ItemCardapio(nome: 'CAVALA (POSTA)', preco: 80),
        const ItemCardapio(nome: 'CARANGUEJO NATURAL', preco: 35),
      ]);
    });

    test('devolve na ordem de leitura, não na ordem que o OCR entregou', () {
      final itens = extrairItensCardapioPorPosicao([
        _linha('R\$ 50,00', x: 760, y: 130, largura: 80),
        _linha('R\$ 35,00', x: 760, y: 100, largura: 80),
        _linha('SEGUNDO', x: 460, y: 130, largura: 220),
        _linha('PRIMEIRO', x: 460, y: 100, largura: 220),
      ]);

      expect(itens.map((e) => e.nome), ['PRIMEIRO', 'SEGUNDO']);
    });

    test('cada nome é usado por um preço só', () {
      final itens = extrairItensCardapioPorPosicao([
        _linha('ITEM UNICO', x: 40, y: 100, largura: 180),
        _linha('R\$ 10,00', x: 350, y: 100, largura: 80),
        // segundo preço na mesma altura, sem nome próprio
        _linha('R\$ 20,00', x: 600, y: 100, largura: 80),
      ]);

      expect(itens, hasLength(1));
      expect(itens.single.preco, 10);
    });

    test('cabeçalho de seção não vira item por não ter preço na altura dele',
        () {
      final itens = extrairItensCardapioPorPosicao([
        _linha('Caranguejo', x: 460, y: 60, largura: 120),
        _linha('CARANGUEJO NATURAL', x: 460, y: 100, largura: 220),
        _linha('R\$ 35,00', x: 760, y: 100, largura: 80),
      ]);

      expect(itens, [
        const ItemCardapio(nome: 'CARANGUEJO NATURAL', preco: 35),
      ]);
    });

    test('preço longe demais do nome não é pareado', () {
      final itens = extrairItensCardapioPorPosicao([
        _linha('NOME NA PONTA ESQUERDA', x: 0, y: 100, largura: 150),
        // quase a largura inteira da página de distância
        _linha('R\$ 35,00', x: 900, y: 100, largura: 80),
      ]);

      expect(itens, isEmpty);
    });

    test('linha torta ainda casa, pela sobreposição vertical', () {
      final itens = extrairItensCardapioPorPosicao([
        _linha('BATATA INGLESA', x: 40, y: 100, altura: 24, largura: 180),
        // o preço desceu 8px por causa do enquadramento
        _linha('R\$ 30,00', x: 350, y: 108, altura: 18, largura: 80),
      ]);

      expect(itens.single.preco, 30);
    });

    test('item inteiro numa linha só continua funcionando', () {
      final itens = extrairItensCardapioPorPosicao([
        _linha('SKOL ........ R\$ 12,00', x: 40, y: 100, largura: 400),
      ]);

      expect(itens, [const ItemCardapio(nome: 'SKOL', preco: 12)]);
    });

    test('lista vazia devolve lista vazia', () {
      expect(extrairItensCardapioPorPosicao(const []), isEmpty);
    });
  });

  group('cardápio Barraca Mar e Sol', () {
    /// Reproduz o trecho que falhou no teste real: duas colunas, nome à
    /// esquerda, preço alinhado à direita, e o OCR devolvendo os nomes antes
    /// de todos os preços.
    test('lê as duas colunas de um cardápio de barraca', () {
      final linhas = <LinhaReconhecida>[];

      const esquerda = [
        ('CAVALA (POSTA)', 80.0),
        ('PESCADA AMARELA (POSTA)', 90.0),
        ('BATATA INGLESA', 30.0),
        ('BATATA DOCE', 25.0),
        ('CALDO DE PEIXE', 10.0),
      ];
      const direita = [
        ('CARANGUEJO NATURAL', 35.0),
        ('CARANGUEJO A DELICIA', 50.0),
        ('PATINHA DE CARANGUEJO', 40.0),
        ('CAMARAO ALHO E OLEO', 70.0),
        ('REFRIGERANTE LATA OU KS', 6.0),
      ];

      // Primeiro todos os nomes (como o ML Kit agrupa por bloco)...
      for (var i = 0; i < esquerda.length; i++) {
        linhas.add(_linha(esquerda[i].$1, x: 40, y: 200 + i * 30.0, largura: 250));
      }
      for (var i = 0; i < direita.length; i++) {
        linhas.add(_linha(direita[i].$1, x: 460, y: 200 + i * 30.0, largura: 270));
      }
      // ...e depois todos os preços.
      for (var i = 0; i < esquerda.length; i++) {
        linhas.add(_linha(
          'R\$ ${esquerda[i].$2.toStringAsFixed(2).replaceAll('.', ',')}',
          x: 360,
          y: 200 + i * 30.0,
          largura: 70,
        ));
      }
      for (var i = 0; i < direita.length; i++) {
        linhas.add(_linha(
          'R\$ ${direita[i].$2.toStringAsFixed(2).replaceAll('.', ',')}',
          x: 780,
          y: 200 + i * 30.0,
          largura: 70,
        ));
      }

      final itens = extrairItensCardapioPorPosicao(linhas);

      expect(itens, hasLength(10));
      for (final esperado in [...esquerda, ...direita]) {
        expect(
          itens,
          contains(ItemCardapio(nome: esperado.$1, preco: esperado.$2)),
          reason: '${esperado.$1} nao foi lido',
        );
      }
    });

    test('pela ordem do texto, o mesmo cardápio quase não é lido', () {
      // Guarda a razão de existir do caminho por posição: se um dia alguém
      // trocar de volta para o parser de texto, este teste explica o porquê.
      const textoNaOrdemDoOcr = '''
CAVALA (POSTA)
PESCADA AMARELA (POSTA)
BATATA INGLESA
R\$ 80,00
R\$ 90,00
R\$ 30,00
''';

      expect(extrairItensCardapio(textoNaOrdemDoOcr), hasLength(1));
    });
  });

  group('região de cada item, para marcar na foto', () {
    test('a região cobre o nome e o preço juntos', () {
      final itens = extrairItensCardapioComRegiao([
        _linha('CARANGUEJO NATURAL', x: 460, y: 100, largura: 220, altura: 20),
        _linha('R\$ 35,00', x: 760, y: 102, largura: 80, altura: 16),
      ]);

      final regiao = itens.single;
      // Do começo do nome ao fim do preço, e da borda de cima mais alta à de
      // baixo mais baixa: é a faixa que o olho percorre naquela linha.
      expect(regiao.esquerda, 460);
      expect(regiao.direita, 840);
      expect(regiao.topo, 100);
      expect(regiao.base, 120);
    });

    test('item numa linha só tem a região da própria linha', () {
      final itens = extrairItensCardapioComRegiao([
        _linha('SKOL ..... R\$ 12,00', x: 40, y: 100, largura: 400, altura: 20),
      ]);

      final regiao = itens.single;
      expect(regiao.esquerda, 40);
      expect(regiao.direita, 440);
    });

    test('a região acompanha o item depois da ordenação', () {
      final itens = extrairItensCardapioComRegiao([
        _linha('R\$ 50,00', x: 760, y: 130, largura: 80),
        _linha('R\$ 35,00', x: 760, y: 100, largura: 80),
        _linha('SEGUNDO', x: 460, y: 130, largura: 220),
        _linha('PRIMEIRO', x: 460, y: 100, largura: 220),
      ]);

      expect(itens.map((e) => e.item.nome), ['PRIMEIRO', 'SEGUNDO']);
      expect(itens.first.topo, 100);
      expect(itens.last.topo, 130);
    });

    test('devolve uma região por item lido', () {
      final itens = extrairItensCardapioComRegiao([
        _linha('MUSSARELA', x: 40, y: 100, largura: 180),
        _linha('R\$ 45,00', x: 350, y: 100, largura: 80),
        _linha('CALABRESA', x: 40, y: 130, largura: 180),
        _linha('R\$ 48,00', x: 350, y: 130, largura: 80),
      ]);

      expect(itens, hasLength(2));
      for (final item in itens) {
        expect(item.direita, greaterThan(item.esquerda));
        expect(item.base, greaterThan(item.topo));
      }
    });
  });
}
