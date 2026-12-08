/// Um produto do catálogo, normalmente lido da foto de um cardápio.
class Produto {
  /// Sentinela para [copyWith] aceitar `idEstabelecimento: null` de verdade.
  ///
  /// Sem ela, `?? this.idEstabelecimento` tomaria o nulo por "não informado"
  /// e tirar o produto de um local na tela de edição não teria efeito.
  static const Object _naoInformado = Object();

  int? id;

  /// Nome como está no cardápio, já revisado pelo usuário.
  final String nome;

  /// Preço unitário em reais.
  final double preco;

  /// O local a que este cardápio pertence. Nulo quando o produto foi
  /// cadastrado solto.
  final int? idEstabelecimento;

  /// Nome do local, trazido pelo JOIN só para exibir.
  ///
  /// Não é gravado: a verdade é [idEstabelecimento]. Está aqui para a lista
  /// não precisar de uma consulta por linha só para escrever o cabeçalho.
  final String? nomeEstabelecimento;

  final DateTime criadoEm;
  final DateTime atualizadoEm;

  Produto({
    this.id,
    required this.nome,
    required this.preco,
    this.idEstabelecimento,
    this.nomeEstabelecimento,
    required this.criadoEm,
    required this.atualizadoEm,
  });

  Produto copyWith({
    String? nome,
    double? preco,
    Object? idEstabelecimento = _naoInformado,
    DateTime? atualizadoEm,
  }) {
    return Produto(
      id: id,
      nome: nome ?? this.nome,
      preco: preco ?? this.preco,
      idEstabelecimento: idEstabelecimento == _naoInformado
          ? this.idEstabelecimento
          : idEstabelecimento as int?,
      nomeEstabelecimento: nomeEstabelecimento,
      criadoEm: criadoEm,
      atualizadoEm: atualizadoEm ?? this.atualizadoEm,
    );
  }

  /// Só as colunas que existem na tabela.
  Map<String, Object?> toMap() {
    return {
      'id': id,
      'nome': nome,
      'preco': preco,
      'id_estabelecimento': idEstabelecimento,
      'criado_em': criadoEm.millisecondsSinceEpoch,
      'atualizado_em': atualizadoEm.millisecondsSinceEpoch,
    };
  }

  static Produto fromMap(Map<String, Object?> map) {
    return Produto(
      id: map['id'] as int?,
      nome: (map['nome'] as String?) ?? '',
      preco: (map['preco'] as num?)?.toDouble() ?? 0,
      idEstabelecimento: map['id_estabelecimento'] as int?,
      nomeEstabelecimento: map['nome_estabelecimento'] as String?,
      criadoEm: DateTime.fromMillisecondsSinceEpoch(
        (map['criado_em'] as int?) ?? 0,
      ),
      atualizadoEm: DateTime.fromMillisecondsSinceEpoch(
        (map['atualizado_em'] as int?) ?? 0,
      ),
    );
  }
}
