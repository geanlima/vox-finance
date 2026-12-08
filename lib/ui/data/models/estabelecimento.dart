/// Um lugar onde se consome: a barraca, o bar, a pizzaria.
///
/// Na tela isto se chama **Local**, que é como o usuário fala. O nome
/// `estabelecimento` fica no código e no banco porque "local" já significa
/// outra coisa no projeto (no sync, o que não sai do aparelho).
class Estabelecimento {
  int? id;

  final String nome;

  /// Anotação livre: endereço, telefone, "o da praia".
  final String? observacao;

  final DateTime criadoEm;
  final DateTime atualizadoEm;

  Estabelecimento({
    this.id,
    required this.nome,
    this.observacao,
    required this.criadoEm,
    required this.atualizadoEm,
  });

  /// Sentinela para [copyWith] aceitar `observacao: null` de verdade.
  static const Object _naoInformado = Object();

  Estabelecimento copyWith({
    String? nome,
    Object? observacao = _naoInformado,
    DateTime? atualizadoEm,
  }) {
    return Estabelecimento(
      id: id,
      nome: nome ?? this.nome,
      observacao: observacao == _naoInformado
          ? this.observacao
          : observacao as String?,
      criadoEm: criadoEm,
      atualizadoEm: atualizadoEm ?? this.atualizadoEm,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'nome': nome,
      'observacao': observacao,
      'criado_em': criadoEm.millisecondsSinceEpoch,
      'atualizado_em': atualizadoEm.millisecondsSinceEpoch,
    };
  }

  static Estabelecimento fromMap(Map<String, Object?> map) {
    return Estabelecimento(
      id: map['id'] as int?,
      nome: (map['nome'] as String?) ?? '',
      observacao: map['observacao'] as String?,
      criadoEm: DateTime.fromMillisecondsSinceEpoch(
        (map['criado_em'] as int?) ?? 0,
      ),
      atualizadoEm: DateTime.fromMillisecondsSinceEpoch(
        (map['atualizado_em'] as int?) ?? 0,
      ),
    );
  }
}

/// Um local com quantos produtos ele já tem, para a lista da tela.
class EstabelecimentoComContagem {
  final Estabelecimento local;
  final int produtos;

  /// Quantas mesas já foram abertas aqui, fechadas ou não.
  final int mesas;

  /// Quanto o usuário já pagou neste lugar, somando as mesas fechadas.
  ///
  /// Soma `mesas.valor_pago`, que é o que saiu do bolso — e não o total das
  /// contas. Numa conta rachada entre quatro, o lugar custou ao usuário um
  /// quarto, e é esse número que faz sentido ver no histórico dele.
  final double totalPago;

  /// Quando foi a última mesa aqui. Nulo se nunca houve nenhuma.
  final DateTime? ultimaVisita;

  const EstabelecimentoComContagem({
    required this.local,
    required this.produtos,
    this.mesas = 0,
    this.totalPago = 0,
    this.ultimaVisita,
  });

  bool get temHistorico => mesas > 0;
}
