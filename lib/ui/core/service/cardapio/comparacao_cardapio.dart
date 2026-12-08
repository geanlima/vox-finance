import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';

/// O que acontece com um item quando o cardápio lido encontra o catálogo.
enum MudancaCardapio {
  /// Não existe no catálogo deste local.
  novo,

  /// Já existe, com outro preço.
  precoMudou,

  /// Já existe, com o mesmo preço.
  igual,

  /// Está no catálogo, mas não apareceu nesta foto.
  naoVeioNaFoto,
}

/// Um item do cardápio diante do que o catálogo já tinha.
class ItemComparado {
  final String nome;

  /// O preço que vale depois da importação. Para [MudancaCardapio.naoVeioNaFoto]
  /// é o preço que já estava no catálogo, porque nada muda nele.
  final double preco;

  /// O preço que estava no catálogo. Nulo quando o item é novo.
  final double? precoAnterior;

  final MudancaCardapio mudanca;

  const ItemComparado({
    required this.nome,
    required this.preco,
    required this.precoAnterior,
    required this.mudanca,
  });

  /// Importar este item muda algo no catálogo?
  bool get mudaAlgo =>
      mudanca == MudancaCardapio.novo || mudanca == MudancaCardapio.precoMudou;

  /// O item como ele vai ser gravado.
  ItemCardapio get paraGravar => ItemCardapio(nome: nome, preco: preco);
}

/// O cardápio lido comparado com o catálogo do local, separado por tipo de
/// mudança.
class ComparacaoCardapio {
  final List<ItemComparado> novos;
  final List<ItemComparado> precosMudados;
  final List<ItemComparado> iguais;

  /// O que o catálogo tem e a foto não trouxe.
  ///
  /// Não vira ação nenhuma de propósito: pode ser item que saiu do cardápio,
  /// mas pode ser igualmente um pedaço da foto que o OCR não leu, ou uma
  /// segunda página ainda por fotografar. Apagar produto por ausência numa
  /// foto apagaria histórico por causa de um enquadramento ruim.
  final List<ItemComparado> naoVeioNaFoto;

  const ComparacaoCardapio({
    required this.novos,
    required this.precosMudados,
    required this.iguais,
    required this.naoVeioNaFoto,
  });

  /// Quantos itens a importação mexeria.
  int get quantasMudancas => novos.length + precosMudados.length;

  bool get semMudancas => quantasMudancas == 0;

  /// Tudo que foi lido, mudanças primeiro.
  ///
  /// A ordem é a da pergunta que o usuário faz olhando a tela: "o que vai
  /// mudar?". O que não muda vai para o fim, onde não disputa atenção.
  List<ItemComparado> get lidos => [...novos, ...precosMudados, ...iguais];
}

/// Compara o cardápio lido com os preços que o catálogo já tem.
///
/// [atuais] vem no formato de `ProdutoRepository.precosAtuais`: nome em
/// minúsculas para preço.
///
/// Existe como função solta, sem banco, porque é a regra que o usuário vai
/// conferir item a item antes de autorizar a gravação — e regra que decide o
/// que sobrescreve preço conferido à mão precisa de teste, não de confiança.
ComparacaoCardapio compararComCatalogo(
  List<ItemCardapio> lidos,
  Map<String, double> atuais,
) {
  // Duas linhas com o mesmo nome na mesma foto acontecem (cardápio com a
  // bebida repetida em duas seções). A gravação é upsert, então a última
  // ganha; a comparação segue a mesma regra para não prometer na tela um
  // preço diferente do que vai ficar gravado.
  final porChave = <String, ItemCardapio>{};
  for (final item in lidos) {
    porChave[_chave(item.nome)] = item;
  }

  final novos = <ItemComparado>[];
  final precosMudados = <ItemComparado>[];
  final iguais = <ItemComparado>[];

  for (final entrada in porChave.entries) {
    final item = entrada.value;
    final anterior = atuais[entrada.key];

    if (anterior == null) {
      novos.add(
        ItemComparado(
          nome: item.nome,
          preco: item.preco,
          precoAnterior: null,
          mudanca: MudancaCardapio.novo,
        ),
      );
      continue;
    }

    // Um centavo de diferença é ruído de arredondamento do OCR, não mudança
    // de preço; tratar como mudança encheria a lista de linhas sem conteúdo.
    final mudou = (anterior - item.preco).abs() >= 0.01;

    final comparado = ItemComparado(
      nome: item.nome,
      preco: item.preco,
      precoAnterior: anterior,
      mudanca: mudou ? MudancaCardapio.precoMudou : MudancaCardapio.igual,
    );

    (mudou ? precosMudados : iguais).add(comparado);
  }

  final naoVeioNaFoto = [
    for (final entrada in atuais.entries)
      if (!porChave.containsKey(entrada.key))
        ItemComparado(
          nome: entrada.key,
          preco: entrada.value,
          precoAnterior: entrada.value,
          mudanca: MudancaCardapio.naoVeioNaFoto,
        ),
  ];

  return ComparacaoCardapio(
    novos: novos,
    precosMudados: precosMudados,
    iguais: iguais,
    naoVeioNaFoto: naoVeioNaFoto,
  );
}

String _chave(String nome) => nome.trim().toLowerCase();
