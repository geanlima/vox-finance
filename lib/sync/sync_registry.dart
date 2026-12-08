/// Registro central do que sincroniza e como.
///
/// Esta e a unica fonte de verdade sobre o sync: a migration usa a lista para
/// criar as colunas, o cliente usa para montar os lotes de envio, e a API usa a
/// mesma nomenclatura nas rotas. Mexer no sync comeca por aqui.
library;

/// Nome das colunas que o motor de sync e dono.
///
/// Todas levam o prefixo `sync_` de proposito: varias tabelas do app ja tem um
/// `atualizado_em` que e campo de negocio (preco monitorado, limite de metrica),
/// com semantica diferente de "versao da linha". Reaproveitar aquela coluna
/// misturaria as duas coisas.
abstract final class SyncCols {
  /// Identidade global da linha (UUID v4 em texto).
  ///
  /// O `id` INTEGER AUTOINCREMENT continua existindo e continua sendo a chave
  /// usada pelas 47 FKs locais; ele so nao sai do aparelho, porque dois
  /// aparelhos geram o mesmo `id` para linhas diferentes.
  static const String id = 'sync_id';

  /// Dono da linha: o `uid` do Firebase Auth. Nulo enquanto ninguem fez login.
  ///
  /// O Firebase fica no projeto apenas como provedor de identidade. Quem guarda
  /// os dados e o Postgres da API; a API so valida o token e le o uid dele.
  static const String usuarioId = 'sync_usuario_id';

  /// Epoch em ms da ultima alteracao local. E a versao da linha.
  static const String versao = 'sync_versao';

  /// Lapide: 1 = apagada. Exclusao fisica nao propaga, porque o outro
  /// aparelho nao tem como saber que a linha existiu.
  static const String excluido = 'sync_excluido';

  /// Fila de saida: 1 = o servidor ainda nao confirmou esta versao.
  static const String pendente = 'sync_pendente';

  /// Todas as colunas de sync, na ordem em que sao criadas.
  static const List<String> todas = [
    id,
    usuarioId,
    versao,
    excluido,
    pendente,
  ];
}

/// Uma tabela que participa do sync.
class SyncTable {
  /// Nome da tabela no SQLite local e no Postgres central.
  final String nome;

  /// Colunas FK que guardam um `id` INTEGER local e precisam ser traduzidas
  /// para o `sync_id` da linha referenciada antes de subir (e de volta ao
  /// descer). Mapa: coluna local -> tabela referenciada.
  final Map<String, String> fks;

  /// Colunas que nunca saem do aparelho: caminho de arquivo, cache, estado de
  /// UI. Ficam de fora do payload.
  final List<String> colunasLocais;

  /// Nome da coluna de chave primaria local. E `id` em 24 das 25 tabelas.
  ///
  /// Importa porque a PK local e justamente o que **nao** pode viajar: ela
  /// significa coisas diferentes em cada aparelho. A excecao e
  /// `investimento_cdi_config`, onde a PK **e** a FK (`id_carteira INTEGER
  /// PRIMARY KEY`); la ela nao e removida do payload, e sobe traduzida para o
  /// `sync_id` da carteira como qualquer outra FK.
  final String pk;

  const SyncTable(
    this.nome, {
    this.fks = const {},
    this.colunasLocais = const [],
    this.pk = 'id',
  });
}

/// As tabelas que sincronizam, **em ordem topologica**: pai antes de filho.
///
/// Aplicar as mudancas recebidas nesta ordem garante que, quando uma linha
/// filha chega, a linha pai que ela referencia por `sync_id` ja existe local.
/// Enviar na mesma ordem evita que o servidor receba um filho orfao.
const List<SyncTable> kSyncTables = [
  // ---- cadastros base, sem dependencia ----
  SyncTable('conta_bancaria'),
  SyncTable('cartao_credito', colunasLocais: ['foto_path']),
  SyncTable('categorias_personalizadas'),
  SyncTable('fontes_renda'),
  SyncTable('despesas_fixas'),
  SyncTable('lembretes'),
  SyncTable('pessoas_me_devem', fks: {
    'id_cartao': 'cartao_credito',
  }),
  SyncTable('planejamentos_despesa'),
  SyncTable('investimento_carteiras'),
  SyncTable('investimento_bluminers_config', pk: 'id_carteira', fks: {
    'id_carteira': 'investimento_carteiras',
  }),
  SyncTable('investimento_bluminers_rentabilidade'),
  SyncTable('monitoramento_precos'),
  // Onde o cardapio foi lido. Antes de produtos: e pai dele.
  SyncTable('estabelecimentos'),
  // Catalogo lido de cardapio: a foto e tirada no celular, e o produto tem
  // de aparecer tambem na web para lancar a conta de lá.
  SyncTable('produtos', fks: {
    'id_estabelecimento': 'estabelecimentos',
  }),

  // ---- primeiro nivel de dependencia ----
  SyncTable('subcategorias_personalizadas', fks: {
    'id_categoria_personalizada': 'categorias_personalizadas',
  }),
  SyncTable('cartao_credito_calendario', fks: {
    'id_cartao': 'cartao_credito',
  }),
  SyncTable('destinos_renda', fks: {
    'id_fonte': 'fontes_renda',
  }),
  SyncTable('fatura_cartao', fks: {
    'id_cartao': 'cartao_credito',
  }),
  SyncTable('monitoramento_precos_ofertas', fks: {
    'id_monitoramento': 'monitoramento_precos',
  }),
  SyncTable('investimento_cdi_config', pk: 'id_carteira', fks: {
    // Aqui a PK E a FK: `id_carteira INTEGER PRIMARY KEY`.
    'id_carteira': 'investimento_carteiras',
  }),

  // ---- lancamentos: o coracao, depende dos cadastros ----
  SyncTable('lancamentos', fks: {
    'id_cartao': 'cartao_credito',
    'id_conta': 'conta_bancaria',
    'id_categoria_personalizada': 'categorias_personalizadas',
    'id_subcategoria_personalizada': 'subcategorias_personalizadas',
  }),

  // ---- o que depende de lancamentos ----
  SyncTable('mesas', fks: {
    'id_estabelecimento': 'estabelecimentos',
    'id_lancamento': 'lancamentos',
  }),
  SyncTable('consumo_itens', fks: {
    'id_mesa': 'mesas',
    'id_lancamento': 'lancamentos',
    'id_produto': 'produtos',
  }),
  SyncTable('conta_pagar', fks: {
    'id_cartao': 'cartao_credito',
    'id_conta': 'conta_bancaria',
    'id_lancamento': 'lancamentos',
  }),
  SyncTable('fatura_cartao_lancamento', fks: {
    'id_fatura': 'fatura_cartao',
    'id_lancamento': 'lancamentos',
  }),
  SyncTable('investimento_cdi_movimentos', fks: {
    'id_carteira': 'investimento_carteiras',
    'id_lancamento': 'lancamentos',
  }),
  SyncTable('investimento_cdi_rendimentos', fks: {
    'id_carteira': 'investimento_carteiras',
    'id_lancamento': 'lancamentos',
  }),
  SyncTable('planejamentos_despesa_itens', fks: {
    'planejamento_id': 'planejamentos_despesa',
    'id_categoria_personalizada': 'categorias_personalizadas',
    'id_subcategoria_personalizada': 'subcategorias_personalizadas',
  }),
  SyncTable('metricas_limites', fks: {
    'id_categoria_personalizada': 'categorias_personalizadas',
    'id_subcategoria_personalizada': 'subcategorias_personalizadas',
  }),
];

/// As mesmas tabelas de [kSyncTables], indexadas por nome.
///
/// O motor e o tradutor consultam por nome a cada linha; varrer a lista 25
/// vezes por linha seria desperdicio num pull de milhares de linhas.
final Map<String, SyncTable> kSyncTabelasPorNome = {
  for (final t in kSyncTables) t.nome: t,
};

/// Tabelas que ficam de fora do sync, com o motivo.
///
/// Documentado aqui para que a decisao nao se perca: cada uma destas foi
/// avaliada e descartada, nao esquecida.
const Map<String, String> kTabelasForaDoSync = {
  'usuarios':
      'A conta passa a viver na API. O registro local guarda apenas a sessao.',
  'integracao_faturas_cache':
      'Cache de uma API externa; cada aparelho rebusca quando precisa.',
  'integracao_faturas_cache_itens': 'Idem, filho do cache.',
  'metricas_alertas_disparados':
      'Registra "ja avisei neste aparelho". E local por natureza: o celular '
          'notificar nao significa que o navegador tambem notificou.',
  'monitoramento_precos_ofertas_historico':
      'Serie historica que cresce sem limite. Fica de fora da primeira versao '
          'para nao inflar cada sync; pode entrar depois com janela de datas.',
  'investimento_bluminers_movimentos':
      'Tem FK polimorfica (origem TEXT + id_origem INTEGER) que nao da para '
          'traduzir sem antes resolver para que tabela id_origem aponta.',
};

/// Nome da tabela local que guarda o estado do sync (cursor, dono, aparelho).
const String kSyncEstadoTable = 'sync_estado';

/// Tabela local da fila de entrada: linhas que baixaram do servidor mas ainda
/// nao puderam ser aplicadas porque a linha pai que elas referenciam nao
/// existe aqui. Guardadas em disco de proposito -- o cursor avanca mesmo com
/// a fila cheia, entao ela e a unica copia daquela linha.
const String kSyncFilaEntradaTable = 'sync_fila_entrada';

/// Tabela local das lapides: o que foi apagado e ainda nao subiu.
const String kSyncLapidesTable = 'sync_lapides';

/// Chave em [kSyncEstadoTable] que desliga os gatilhos enquanto o sync aplica
/// o que baixou do servidor.
const String kSyncAplicandoChave = 'sync_aplicando';

/// Chave em [kSyncEstadoTable] com o `uid` do dono logado neste aparelho.
const String kSyncDonoChave = 'sync_dono';

/// Chave em [kSyncEstadoTable] com o cursor do ultimo pull aplicado.
const String kSyncCursorChave = 'sync_cursor';

/// Chave em [kSyncEstadoTable] com o identificador deste aparelho.
const String kSyncAparelhoChave = 'sync_aparelho';
