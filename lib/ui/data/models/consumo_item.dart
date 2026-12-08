/// Um item consumido numa conta, ligado ao lançamento que a pagou.
///
/// [nome] e [precoUnitario] são cópia do produto no momento do lançamento, e
/// não uma leitura do catálogo na hora de exibir: preço de cardápio muda, e a
/// conta de março tem de continuar mostrando o que se pagou em março.
class ConsumoItem {
  int? id;

  /// Mesa em que o item foi consumido. Nulo nas contas lançadas direto, sem
  /// mesa — inclusive as de antes de a mesa existir.
  int? idMesa;

  /// Lançamento que pagou a conta. Fica nulo enquanto a mesa está aberta: o
  /// item já existe, o pagamento ainda não.
  int? idLancamento;

  /// Produto de origem no catálogo. Fica nulo se o produto for apagado —
  /// o histórico da conta não some com ele.
  final int? idProduto;

  final String nome;
  final double precoUnitario;
  final double quantidade;
  final DateTime criadoEm;

  ConsumoItem({
    this.id,
    this.idMesa,
    this.idLancamento,
    this.idProduto,
    required this.nome,
    required this.precoUnitario,
    required this.quantidade,
    required this.criadoEm,
  });

  /// Quanto esse item pesou na conta.
  double get total => precoUnitario * quantidade;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'id_mesa': idMesa,
      'id_lancamento': idLancamento,
      'id_produto': idProduto,
      'nome': nome,
      'preco_unitario': precoUnitario,
      'quantidade': quantidade,
      'criado_em': criadoEm.millisecondsSinceEpoch,
    };
  }

  static ConsumoItem fromMap(Map<String, Object?> map) {
    return ConsumoItem(
      id: map['id'] as int?,
      idMesa: map['id_mesa'] as int?,
      idLancamento: map['id_lancamento'] as int?,
      idProduto: map['id_produto'] as int?,
      nome: (map['nome'] as String?) ?? '',
      precoUnitario: (map['preco_unitario'] as num?)?.toDouble() ?? 0,
      quantidade: (map['quantidade'] as num?)?.toDouble() ?? 1,
      criadoEm: DateTime.fromMillisecondsSinceEpoch(
        (map['criado_em'] as int?) ?? 0,
      ),
    );
  }
}
