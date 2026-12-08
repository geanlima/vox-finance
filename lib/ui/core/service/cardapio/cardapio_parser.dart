/// Transforma o texto cru do OCR na lista de itens de um cardápio.
///
/// Fica separado de tela e de banco de propósito: é a peça que mais erra e a
/// única que dá para testar sem câmera, sem SQLite e sem Flutter.
library;

/// Um item reconhecido no cardápio: o que se come e quanto custa.
class ItemCardapio {
  /// Nome como apareceu no cardápio, já limpo de pontilhado e de `R$`.
  final String nome;

  /// Preço unitário em reais.
  final double preco;

  const ItemCardapio({required this.nome, required this.preco});

  @override
  String toString() => 'ItemCardapio($nome, $preco)';

  @override
  bool operator ==(Object other) =>
      other is ItemCardapio && other.nome == nome && other.preco == preco;

  @override
  int get hashCode => Object.hash(nome, preco);
}

/// Tamanho máximo do nome guardado.
///
/// Cardápio bom tem nome curto; passando daqui é quase sempre a descrição do
/// prato que o OCR colou na mesma linha, e nome gigante estraga a lista.
const int _tamanhoMaximoNome = 60;

/// Faixa de preço aceita.
///
/// Fora dela o número quase nunca é preço: CEP, telefone e ano caem acima, e
/// zero não é preço de item nenhum.
const double _precoMinimo = 0.01;
const double _precoMaximo = 9999.99;

/// Palavras que marcam linha de nota fiscal ou de rodapé, não item de menu.
///
/// A lista é curta por escolha: cada palavra aqui é um item que o usuário
/// deixa de ver na tela de revisão, e falso negativo é mais difícil de
/// perceber do que falso positivo — na revisão ele apaga o que não quer.
const Set<String> _palavrasDeRuido = {
  'total',
  'subtotal',
  'troco',
  'cnpj',
  'cpf',
  'mesa',
  'cep',
  'telefone',
  'whatsapp',
  'cardapio',
  'menu',
};

/// Um `R$` que o OCR entregou torto, isolado como palavra.
///
/// Limitado a token inteiro de propósito: `RS` dentro de `ARROZ` não é
/// símbolo de moeda, e apagar no meio da palavra estragaria o nome.
final RegExp _marcadorDeRealTorto = RegExp(
  r'(?<![A-Za-zÀ-ÿ0-9])[RNQ][\$S5](?![A-Za-zÀ-ÿ0-9])',
  caseSensitive: false,
);

/// Preço no fim do trecho: `45,00`, `R$ 45,00`, `1.234,56`, `45.00`, `R$ 45`.
///
/// Ancorado no fim porque é onde o preço fica em praticamente todo cardápio
/// (alinhado à direita, com ou sem pontilhado antes).
final RegExp _precoNoFim = RegExp(
  r'(R\$\s*)?(\d{1,3}(?:\.\d{3})+|\d+)(?:[,.](\d{2}))?\s*$',
);

/// Preço em qualquer posição, só com centavos explícitos.
///
/// Usada apenas para descobrir se a linha traz duas colunas de itens. Exige
/// os centavos porque aqui não há a âncora do fim da linha para segurar o
/// falso positivo.
final RegExp _precoEmQualquerLugar = RegExp(
  r'(?:R\$\s*)?(?<!\d)(?:\d{1,3}(?:\.\d{3})+|\d+)[,.]\d{2}(?!\d)',
);

/// Lê o texto devolvido pelo OCR e devolve os itens com preço.
///
/// Nunca lança: texto ilegível devolve lista vazia, e a tela de revisão é
/// quem avisa o usuário.
List<ItemCardapio> extrairItensCardapio(String textoOcr) {
  final linhas = textoOcr
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .toList();

  final itens = <ItemCardapio>[];

  // Nomes lidos que ainda não encontraram preço. Cardápio escreve o preço na
  // linha de baixo com frequência, e sem guardar o nome o item se perde.
  final nomesPendentes = <String>[];

  for (final linha in linhas) {
    for (final trecho in _separarColunas(linha)) {
      final lido = _classificar(trecho);

      if (lido.tipo == _Tipo.descartar) continue;

      if (lido.tipo == _Tipo.soNome) {
        nomesPendentes.add(lido.nome);
        continue;
      }

      final nome = lido.tipo == _Tipo.itemCompleto
          ? lido.nome
          : _escolherNomePendente(nomesPendentes);

      // O preço fecha o item: o que sobrou de nome pendente era cabeçalho de
      // seção ou descrição, e arrastá-lo para o próximo preço daria item com
      // nome de outro.
      nomesPendentes.clear();

      if (nome == null) continue;
      itens.add(ItemCardapio(nome: nome, preco: lido.preco));
    }
  }

  return _semRepetidos(itens);
}

/// O que um trecho de texto reconhecido é.
enum _Tipo { itemCompleto, soPreco, soNome, descartar }

/// Um trecho já lido: que tipo é, e o que dá para aproveitar dele.
class _Trecho {
  final _Tipo tipo;
  final String nome;
  final double preco;

  const _Trecho(this.tipo, {this.nome = '', this.preco = 0});
}

/// Classifica um trecho de uma linha: item inteiro, só preço, só nome ou lixo.
_Trecho _classificar(String trecho) {
  final match = _precoNoFim.firstMatch(trecho);
  final preco = match == null ? null : _precoDoMatch(match);

  if (match == null || preco == null) {
    final nome = _limparNome(trecho);
    return _pareceNome(nome)
        ? _Trecho(_Tipo.soNome, nome: nome)
        : const _Trecho(_Tipo.descartar);
  }

  final nome = _limparNome(trecho.substring(0, match.start));
  if (_pareceNome(nome)) {
    return _Trecho(_Tipo.itemCompleto, nome: nome, preco: preco);
  }
  return _Trecho(_Tipo.soPreco, preco: preco);
}

/// Quebra uma linha que trouxe duas colunas de itens em trechos de um item.
///
/// `Mussarela 45,00 Calabresa 48,00` vira dois trechos, cada um terminando no
/// próprio preço — e aí a regra de "preço no fim" vale para os dois.
List<String> _separarColunas(String linha) {
  final precos = _precoEmQualquerLugar.allMatches(linha).toList();
  if (precos.length < 2) return [linha];

  final trechos = <String>[];
  var inicio = 0;
  for (final p in precos) {
    trechos.add(linha.substring(inicio, p.end));
    inicio = p.end;
  }

  // O que vier depois do último preço é nome sem preço: vale como pendente
  // para a linha seguinte.
  final resto = linha.substring(inicio).trim();
  if (resto.isNotEmpty) trechos.add(resto);

  return trechos;
}

/// Converte o preço casado em reais, ou devolve nulo se não for preço.
double? _precoDoMatch(RegExpMatch match) {
  final temMarcadorReal = match.group(1) != null;
  final inteiro = match.group(2)!;
  final centavos = match.group(3);

  // Número inteiro sem `R$` não é tratado como preço: `Serve 2` e `Combo 3`
  // terminam em dígito, e inventar item errado custa mais do que deixar um
  // item de fora — o usuário tem o cardápio na mão na hora de revisar.
  if (centavos == null && !temMarcadorReal) return null;

  final semMilhar = inteiro.replaceAll('.', '');
  final valor = double.tryParse('$semMilhar.${centavos ?? '00'}');
  if (valor == null) return null;
  if (valor < _precoMinimo || valor > _precoMaximo) return null;

  return valor;
}

/// Tira do nome o pontilhado, os marcadores de lista e o `R$` solto.
String _limparNome(String bruto) {
  var nome = bruto
      .replaceAll(RegExp(r'R\$', caseSensitive: false), ' ')
      // `R$` sai do OCR como `RS`, `R5`, `N$`, `NS`... Tirar só a forma certa
      // deixa o resto virar nome de item: foi assim que `RS` e `QS` entraram
      // no catálogo como se fossem pratos.
      .replaceAll(_marcadorDeRealTorto, ' ')
      .replaceAll(RegExp(r'[.·•*_]{2,}'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  nome = nome.replaceAll(RegExp(r'^[-–—•·*:,.\s]+'), '');
  nome = nome.replaceAll(RegExp(r'[-–—•·*:,.\s]+$'), '');

  if (nome.length > _tamanhoMaximoNome) {
    nome = nome.substring(0, _tamanhoMaximoNome).trim();
  }

  return nome;
}

/// Decide se o texto serve de nome de item.
bool _pareceNome(String nome) {
  if (nome.length < 2) return false;

  // Pelo menos três letras: descarta linha que é só número, só símbolo,
  // resto de pontilhado, e os cacos de duas letras que o OCR produz ao
  // quebrar `R$` (`OS`, `AS`, `QS`, `PS`). Nenhum deles é prato; o custo é
  // perder um item de nome com duas letras, que cardápio não costuma ter.
  final letras = RegExp(r'[A-Za-zÀ-ÿ]').allMatches(nome).length;
  if (letras < 3) return false;

  final minusculo = nome.toLowerCase();
  for (final ruido in _palavrasDeRuido) {
    if (minusculo.contains(ruido)) return false;
  }

  return true;
}

/// Escolhe, entre os nomes que ainda não têm preço, o que é do item.
///
/// Cabeçalho de seção (`BEBIDAS`) vem antes do item, e descrição do prato vem
/// depois do nome. Então: joga fora o que parece cabeçalho e fica com o
/// primeiro que sobrar, que é o nome — a descrição vem atrás dele.
String? _escolherNomePendente(List<String> pendentes) {
  if (pendentes.isEmpty) return null;
  if (pendentes.length == 1) return pendentes.first;

  final semCabecalho = pendentes.where((n) => !_pareceCabecalho(n)).toList();
  if (semCabecalho.isNotEmpty) return semCabecalho.first;

  // Só cabeçalhos: o de baixo é o mais próximo do preço.
  return pendentes.last;
}

/// Linha toda em maiúsculas e sem dígito: título de seção do cardápio.
bool _pareceCabecalho(String nome) {
  if (RegExp(r'\d').hasMatch(nome)) return false;
  return nome == nome.toUpperCase();
}

/// Tira item repetido, mantendo a primeira leitura.
///
/// Cardápio repete o mesmo nome em seções diferentes (`Refrigerante` na seção
/// de bebidas e no combo), e a lista de revisão com linha duplicada faz o
/// usuário salvar o produto duas vezes.
List<ItemCardapio> _semRepetidos(List<ItemCardapio> itens) {
  final vistos = <String>{};
  final saida = <ItemCardapio>[];

  for (final item in itens) {
    final chave = item.nome.toLowerCase();
    if (!vistos.add(chave)) continue;
    saida.add(item);
  }

  return saida;
}

// ---------------------------------------------------------------------------
// Leitura por posição na imagem
// ---------------------------------------------------------------------------

/// Uma linha reconhecida pelo OCR, com onde ela está na foto.
///
/// Guarda só números: assim a regra de pareamento fica testável sem ML Kit,
/// sem câmera e sem Flutter, igual ao resto deste arquivo.
class LinhaReconhecida {
  final String texto;
  final double esquerda;
  final double topo;
  final double direita;
  final double base;

  const LinhaReconhecida({
    required this.texto,
    required this.esquerda,
    required this.topo,
    required this.direita,
    required this.base,
  });

  double get altura => base - topo;
  double get centroVertical => (topo + base) / 2;
}

/// Lê os itens usando a posição de cada linha na foto.
///
/// É este o caminho que vale num cardápio de verdade. O de restaurante é
/// quase sempre em duas colunas, com o nome à esquerda, pontilhado no meio e
/// o preço alinhado à direita — e nesse desenho o ML Kit devolve os nomes num
/// bloco e os preços em outro. Lendo só a ordem do texto
/// ([extrairItensCardapio]), o resultado é uma pilha de nomes seguida de uma
/// pilha de preços, e nada casa.
///
/// Com a caixa de cada linha dá para fazer o que o olho faz: para cada preço,
/// procurar o nome **na mesma altura, à esquerda e mais perto**.
List<ItemCardapio> extrairItensCardapioPorPosicao(
  List<LinhaReconhecida> linhas,
) =>
    extrairItensCardapioComRegiao(linhas).map((e) => e.item).toList();

/// O mesmo que [extrairItensCardapioPorPosicao], guardando onde cada item
/// está na foto.
List<ItemCardapioPosicionado> extrairItensCardapioComRegiao(
  List<LinhaReconhecida> linhas,
) {
  if (linhas.isEmpty) return const [];

  final itens = <ItemCardapioPosicionado>[];
  final nomesLivres = <_NomePosicionado>[];
  final precosSoltos = <_PrecoPosicionado>[];

  for (final linha in linhas) {
    // Linha com dois preços é coluna dupla colada pelo OCR; a quebra por
    // texto resolve, e aí a posição não acrescenta nada.
    final trechos = _separarColunas(linha.texto);
    if (trechos.length > 1) {
      for (final item in extrairItensCardapio(linha.texto)) {
        // Coluna dupla colada pelo OCR: a caixa é a da linha inteira, porque
        // não dá para saber que pedaço dela é de cada item.
        itens.add(ItemCardapioPosicionado.unindo(item, linha));
      }
      continue;
    }

    final lido = _classificar(linha.texto);
    switch (lido.tipo) {
      case _Tipo.itemCompleto:
        itens.add(ItemCardapioPosicionado.unindo(
          ItemCardapio(nome: lido.nome, preco: lido.preco),
          linha,
        ));
      case _Tipo.soNome:
        nomesLivres.add(_NomePosicionado(lido.nome, linha));
      case _Tipo.soPreco:
        precosSoltos.add(_PrecoPosicionado(lido.preco, linha));
      case _Tipo.descartar:
        break;
    }
  }

  // Largura da foto, medida pelo próprio texto: o limite de distância precisa
  // acompanhar o tamanho da imagem, senão vira número mágico que só serve
  // para a resolução em que foi calibrado.
  var maisEsquerda = double.infinity;
  var maisDireita = -double.infinity;
  for (final linha in linhas) {
    if (linha.esquerda < maisEsquerda) maisEsquerda = linha.esquerda;
    if (linha.direita > maisDireita) maisDireita = linha.direita;
  }
  final larguraPagina = maisDireita - maisEsquerda;

  final usados = <_NomePosicionado>{};

  for (final preco in precosSoltos) {
    final nome = _nomeMaisProximo(
      preco,
      nomesLivres,
      usados,
      larguraPagina,
    );
    if (nome == null) continue;

    usados.add(nome);
    itens.add(ItemCardapioPosicionado.unindo(
      ItemCardapio(nome: nome.nome, preco: preco.valor),
      nome.linha,
      preco.linha,
    ));
  }

  // De volta à ordem de leitura: de cima para baixo, e da esquerda para a
  // direita. A lista de revisão tem de bater com o papel na mão do usuário.
  itens.sort((a, b) {
    final porLinha = a.topo.compareTo(b.topo);
    return porLinha != 0 ? porLinha : a.esquerda.compareTo(b.esquerda);
  });

  return _semRepetidosPosicionados(itens);
}

/// Tira item repetido, mantendo a primeira leitura.
///
/// Mesma regra de [_semRepetidos], aqui preservando a região de cada item.
List<ItemCardapioPosicionado> _semRepetidosPosicionados(
  List<ItemCardapioPosicionado> itens,
) {
  final vistos = <String>{};
  final saida = <ItemCardapioPosicionado>[];

  for (final item in itens) {
    if (!vistos.add(item.item.nome.toLowerCase())) continue;
    saida.add(item);
  }

  return saida;
}

/// O nome que pertence a este preço, se houver um.
_NomePosicionado? _nomeMaisProximo(
  _PrecoPosicionado preco,
  List<_NomePosicionado> candidatos,
  Set<_NomePosicionado> usados,
  double larguraPagina,
) {
  // Metade da página: o bastante para atravessar o pontilhado mais comprido
  // de uma coluna, e pouco para o preço de uma coluna pegar o nome da outra.
  final distanciaMaxima = larguraPagina * 0.5;

  // Folga para o nome que invade um pouco a faixa do preço, coisa que o
  // enquadramento torto da foto produz o tempo todo.
  final folga = preco.linha.altura * 0.6;

  _NomePosicionado? melhor;
  var menorDistancia = double.infinity;

  for (final candidato in candidatos) {
    if (usados.contains(candidato)) continue;
    if (!_naMesmaAltura(candidato.linha, preco.linha)) continue;

    final distancia = preco.linha.esquerda - candidato.linha.direita;
    if (distancia < -folga) continue; // o nome está à direita do preço
    if (distancia > distanciaMaxima) continue;

    if (distancia < menorDistancia) {
      menorDistancia = distancia;
      melhor = candidato;
    }
  }

  return melhor;
}

/// Duas linhas estão na mesma altura quando se sobrepõem na vertical.
///
/// Sobreposição, e não "centros próximos": o nome costuma estar em corpo
/// maior que o preço, e comparar só os centros erra justamente nas linhas
/// altas, que são os pratos com nome comprido.
bool _naMesmaAltura(LinhaReconhecida a, LinhaReconhecida b) {
  final inicio = a.topo > b.topo ? a.topo : b.topo;
  final fim = a.base < b.base ? a.base : b.base;
  final sobreposicao = fim - inicio;
  if (sobreposicao <= 0) return false;

  final menorAltura = a.altura < b.altura ? a.altura : b.altura;
  if (menorAltura <= 0) return false;

  // Encostar de raspão não é "mesma linha": exige metade da linha mais baixa.
  return sobreposicao >= menorAltura * 0.5;
}

class _NomePosicionado {
  final String nome;
  final LinhaReconhecida linha;

  const _NomePosicionado(this.nome, this.linha);
}

class _PrecoPosicionado {
  final double valor;
  final LinhaReconhecida linha;

  const _PrecoPosicionado(this.valor, this.linha);
}

/// Um item lido, com a região que ele ocupa na foto.
///
/// A região é a união da caixa do nome com a do preço — ou seja, a faixa que
/// o olho percorre da esquerda para a direita naquela linha do cardápio. É
/// com ela que a tela desenha a marcação em cima da imagem, para o usuário
/// conferir no papel, e não numa lista solta, o que o app entendeu.
class ItemCardapioPosicionado {
  final ItemCardapio item;

  final double esquerda;
  final double topo;
  final double direita;
  final double base;

  const ItemCardapioPosicionado({
    required this.item,
    required this.esquerda,
    required this.topo,
    required this.direita,
    required this.base,
  });

  /// A região que cobre as duas caixas.
  static ItemCardapioPosicionado unindo(
    ItemCardapio item,
    LinhaReconhecida a, [
    LinhaReconhecida? b,
  ]) {
    final outra = b ?? a;
    return ItemCardapioPosicionado(
      item: item,
      esquerda: a.esquerda < outra.esquerda ? a.esquerda : outra.esquerda,
      topo: a.topo < outra.topo ? a.topo : outra.topo,
      direita: a.direita > outra.direita ? a.direita : outra.direita,
      base: a.base > outra.base ? a.base : outra.base,
    );
  }
}
