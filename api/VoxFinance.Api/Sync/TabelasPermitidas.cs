namespace VoxFinance.Api.Sync;

/// <summary>
/// Lista do que o servidor aceita guardar.
/// </summary>
/// <remarks>
/// Espelha <c>kSyncTables</c> em <c>lib/sync/sync_registry.dart</c> no app.
/// A duplicacao e consciente: sao duas linguagens, e um nome de tabela vindo
/// do cliente sem conferencia deixaria qualquer bug de cliente escrever linha
/// com nome inventado dentro da particao da pessoa. Ao mexer no registro Dart,
/// mexa aqui -- o endpoint <c>GET /sync/tabelas</c> existe para o app conferir
/// no boot se as duas listas batem.
/// </remarks>
public static class TabelasPermitidas
{
    public static readonly IReadOnlySet<string> Nomes = new HashSet<string>(
        StringComparer.Ordinal)
    {
        // cadastros base
        "conta_bancaria",
        "cartao_credito",
        "categorias_personalizadas",
        "fontes_renda",
        "despesas_fixas",
        "lembretes",
        "pessoas_me_devem",
        "planejamentos_despesa",
        "investimento_carteiras",
        "investimento_bluminers_config",
        "investimento_bluminers_rentabilidade",
        "monitoramento_precos",
        "estabelecimentos",
        "produtos",

        // primeiro nivel
        "subcategorias_personalizadas",
        "cartao_credito_calendario",
        "destinos_renda",
        "fatura_cartao",
        "monitoramento_precos_ofertas",
        "investimento_cdi_config",

        // lancamentos e dependentes
        "lancamentos",
        "mesas",
        "consumo_itens",
        "conta_pagar",
        "fatura_cartao_lancamento",
        "investimento_cdi_movimentos",
        "investimento_cdi_rendimentos",
        "planejamentos_despesa_itens",
        "metricas_limites",
    };

    public static bool Aceita(string? tabela) =>
        tabela is not null && Nomes.Contains(tabela);
}
