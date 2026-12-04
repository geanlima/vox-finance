/// Os contratos que viajam entre o app e a API de sync.
///
/// Espelham `api/VoxFinance.Api/Sync/Contratos.cs`. A API serializa em
/// camelCase (padrao do System.Text.Json em minimal API), e por isso as
/// chaves aqui sao `syncId` e `temMais`, nao `sync_id` e `tem_mais`.
library;

/// Uma linha alterada, do jeito que viaja na rede.
class Mudanca {
  /// Tabela a que a linha pertence.
  final String tabela;

  /// Identidade global da linha.
  final String syncId;

  /// Epoch em ms da alteracao. E a versao da linha.
  final int versao;

  /// Lapide: quando `true`, [dados] vem vazio.
  final bool excluido;

  /// As colunas de negocio.
  ///
  /// As FKs aqui **nao** sao `id` INTEGER local: ja estao traduzidas para o
  /// `sync_id` da linha referenciada. O servidor nunca ve o id local, que
  /// significa coisas diferentes em cada aparelho.
  final Map<String, Object?> dados;

  const Mudanca({
    required this.tabela,
    required this.syncId,
    required this.versao,
    this.excluido = false,
    this.dados = const {},
  });

  Map<String, Object?> paraJson() => {
        'tabela': tabela,
        'syncId': syncId,
        'versao': versao,
        'excluido': excluido,
        'dados': dados,
      };

  factory Mudanca.doJson(Map<String, Object?> j) => Mudanca(
        tabela: j['tabela'] as String,
        syncId: j['syncId'] as String,
        versao: (j['versao'] as num).toInt(),
        excluido: j['excluido'] as bool? ?? false,
        dados: (j['dados'] as Map?)?.cast<String, Object?>() ?? const {},
      );

  @override
  String toString() => 'Mudanca($tabela/$syncId v$versao'
      '${excluido ? ', lapide' : ''})';
}

/// Uma linha que o servidor recusou, com o motivo.
class Recusa {
  final String tabela;
  final String syncId;
  final String motivo;

  const Recusa({
    required this.tabela,
    required this.syncId,
    required this.motivo,
  });

  factory Recusa.doJson(Map<String, Object?> j) => Recusa(
        tabela: j['tabela'] as String,
        syncId: j['syncId'] as String,
        motivo: j['motivo'] as String? ?? 'sem motivo',
      );

  @override
  String toString() => '$tabela/$syncId: $motivo';
}

/// Resposta de `POST /sync/enviar`.
class EnviarResposta {
  /// Onde este envio ficou no relogio da conta.
  ///
  /// **Nao serve de cursor de pull.** O relogio e por pessoa e compartilhado
  /// entre os aparelhos dela: se o outro aparelho ficou em 5 e este envio
  /// ficou em 6, adotar 6 como cursor saltaria o 5 para sempre.
  final int cursor;

  final int aceitas;

  /// Recusadas por formato ou tabela desconhecida. Nao adianta reenviar.
  final List<Recusa> recusadas;

  /// Linhas em que o servidor tinha versao mais nova e ficou com a dele.
  /// Vem com o conteudo do servidor, para o app se alinhar na hora.
  final List<Mudanca> conflitos;

  const EnviarResposta({
    required this.cursor,
    required this.aceitas,
    this.recusadas = const [],
    this.conflitos = const [],
  });

  factory EnviarResposta.doJson(Map<String, Object?> j) => EnviarResposta(
        cursor: (j['cursor'] as num?)?.toInt() ?? 0,
        aceitas: (j['aceitas'] as num?)?.toInt() ?? 0,
        recusadas: ((j['recusadas'] as List?) ?? const [])
            .map((e) => Recusa.doJson((e as Map).cast<String, Object?>()))
            .toList(growable: false),
        conflitos: ((j['conflitos'] as List?) ?? const [])
            .map((e) => Mudanca.doJson((e as Map).cast<String, Object?>()))
            .toList(growable: false),
      );
}

/// Resposta de `GET /sync/receber`.
class ReceberResposta {
  final List<Mudanca> mudancas;

  /// Novo cursor. So avance depois de aplicar tudo desta pagina.
  final int cursor;

  /// Quando `true`, a pagina encheu: chame de novo.
  final bool temMais;

  const ReceberResposta({
    this.mudancas = const [],
    required this.cursor,
    required this.temMais,
  });

  factory ReceberResposta.doJson(Map<String, Object?> j) => ReceberResposta(
        mudancas: ((j['mudancas'] as List?) ?? const [])
            .map((e) => Mudanca.doJson((e as Map).cast<String, Object?>()))
            .toList(growable: false),
        cursor: (j['cursor'] as num?)?.toInt() ?? 0,
        temMais: j['temMais'] as bool? ?? false,
      );
}
