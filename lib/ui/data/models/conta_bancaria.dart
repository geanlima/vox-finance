class ContaBancaria {
  int? id;
  String descricao;
  String? banco;
  String? agencia;
  String? numero;
  String? tipo; // ex: 'corrente', 'poupanca'
  bool ativa;

  /// Quanto havia na conta quando o usuario comecou a usar o aplicativo.
  ///
  /// O saldo de hoje nao e guardado: e este valor mais os lancamentos ja
  /// liquidados da conta. Um saldo gravado sairia do lugar no primeiro
  /// lancamento editado ou apagado, e passaria a mentir sem avisar.
  double saldoInicial;

  ContaBancaria({
    this.id,
    required this.descricao,
    this.banco,
    this.agencia,
    this.numero,
    this.tipo,
    this.ativa = true,
    this.saldoInicial = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'descricao': descricao,
      'banco': banco,
      'agencia': agencia,
      'numero': numero,
      'tipo': tipo,
      'ativa': ativa ? 1 : 0,
      'saldo_inicial': saldoInicial,
    };
  }

  factory ContaBancaria.fromMap(Map<String, dynamic> map) {
    return ContaBancaria(
      id: map['id'] as int?,
      descricao: map['descricao'] as String,
      banco: map['banco'] as String?,
      agencia: map['agencia'] as String?,
      numero: map['numero'] as String?,
      tipo: map['tipo'] as String?,
      ativa: (map['ativa'] as int? ?? 1) == 1,
      saldoInicial: (map['saldo_inicial'] as num?)?.toDouble() ?? 0,
    );
  }
}
