/// Uma conta aberta: o que está sendo consumido num lugar, antes de virar
/// lançamento.
///
/// A mesa existe para separar duas coisas que o app tratava como uma só:
/// **consumir** (que acontece aos poucos, e cujo total o usuário quer
/// acompanhar) e **pagar** (que acontece uma vez, e é o que entra no
/// financeiro). Enquanto a mesa está aberta não há lançamento nenhum — e é
/// isso que faz o recurso servir para anotar durante, e não só depois.
class Mesa {
  int? id;

  /// Como o usuário chama essa conta. "Barraca Mar e Sol", "Mesa 7".
  final String nome;

  /// Lugar do cadastro, quando a mesa nasceu de um cardápio importado.
  final int? idEstabelecimento;

  /// Por quantas pessoas a conta vai ser dividida. 1 quando é só do usuário.
  final int pessoas;

  /// Taxa de serviço em percentual, como vem escrita no cardápio (10 = 10%).
  final double taxaServico;

  final bool aberta;

  /// O lançamento gerado no fechamento. Nulo enquanto a mesa está aberta.
  final int? idLancamento;

  /// Quanto saiu do bolso do usuário ao fechar.
  ///
  /// Guardado, e não recalculado: é a resposta da pergunta "quanto eu paguei
  /// naquela noite?", e ela não pode mudar depois só porque alguém mexeu na
  /// quantidade de pessoas ou corrigiu um item meses depois.
  final double? valorPago;

  final DateTime criadoEm;
  final DateTime atualizadoEm;
  final DateTime? fechadoEm;

  /// Nome do local, vindo do JOIN. Não é coluna de `mesas`.
  final String? nomeEstabelecimento;

  Mesa({
    this.id,
    required this.nome,
    this.idEstabelecimento,
    this.pessoas = 1,
    this.taxaServico = 0,
    this.aberta = true,
    this.idLancamento,
    this.valorPago,
    required this.criadoEm,
    required this.atualizadoEm,
    this.fechadoEm,
    this.nomeEstabelecimento,
  });

  /// Sentinela para distinguir "não mexe" de "apaga" em [copyWith].
  static const Object _naoInformado = Object();

  Mesa copyWith({
    String? nome,
    Object? idEstabelecimento = _naoInformado,
    int? pessoas,
    double? taxaServico,
    bool? aberta,
    Object? idLancamento = _naoInformado,
    Object? valorPago = _naoInformado,
    DateTime? atualizadoEm,
    Object? fechadoEm = _naoInformado,
  }) {
    return Mesa(
      id: id,
      nome: nome ?? this.nome,
      idEstabelecimento: idEstabelecimento == _naoInformado
          ? this.idEstabelecimento
          : idEstabelecimento as int?,
      pessoas: pessoas ?? this.pessoas,
      taxaServico: taxaServico ?? this.taxaServico,
      aberta: aberta ?? this.aberta,
      idLancamento: idLancamento == _naoInformado
          ? this.idLancamento
          : idLancamento as int?,
      valorPago: valorPago == _naoInformado
          ? this.valorPago
          : valorPago as double?,
      criadoEm: criadoEm,
      atualizadoEm: atualizadoEm ?? this.atualizadoEm,
      fechadoEm: fechadoEm == _naoInformado
          ? this.fechadoEm
          : fechadoEm as DateTime?,
      nomeEstabelecimento: nomeEstabelecimento,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'nome': nome,
      'id_estabelecimento': idEstabelecimento,
      'pessoas': pessoas,
      'taxa_servico': taxaServico,
      'aberta': aberta ? 1 : 0,
      'id_lancamento': idLancamento,
      'valor_pago': valorPago,
      'criado_em': criadoEm.millisecondsSinceEpoch,
      'atualizado_em': atualizadoEm.millisecondsSinceEpoch,
      'fechado_em': fechadoEm?.millisecondsSinceEpoch,
    };
  }

  static Mesa fromMap(Map<String, Object?> map) {
    final fechado = map['fechado_em'] as int?;

    return Mesa(
      id: map['id'] as int?,
      nome: (map['nome'] as String?) ?? '',
      idEstabelecimento: map['id_estabelecimento'] as int?,
      pessoas: (map['pessoas'] as int?) ?? 1,
      taxaServico: (map['taxa_servico'] as num?)?.toDouble() ?? 0,
      aberta: ((map['aberta'] as int?) ?? 1) == 1,
      idLancamento: map['id_lancamento'] as int?,
      valorPago: (map['valor_pago'] as num?)?.toDouble(),
      criadoEm: DateTime.fromMillisecondsSinceEpoch(
        (map['criado_em'] as int?) ?? 0,
      ),
      atualizadoEm: DateTime.fromMillisecondsSinceEpoch(
        (map['atualizado_em'] as int?) ?? 0,
      ),
      fechadoEm: fechado == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(fechado),
      nomeEstabelecimento: map['nome_estabelecimento'] as String?,
    );
  }
}
