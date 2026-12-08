using System.Text.Json;

namespace VoxFinance.Api.Sync;

/// <summary>Uma linha alterada, do jeito que viaja entre app e API.</summary>
public sealed record Mudanca
{
    /// <summary>Tabela a que a linha pertence (precisa estar na allowlist).</summary>
    public required string Tabela { get; init; }

    /// <summary>Identidade global da linha: o <c>sync_id</c> do app.</summary>
    public required string SyncId { get; init; }

    /// <summary>Epoch em ms da alteracao no aparelho. E a versao da linha.</summary>
    public required long Versao { get; init; }

    /// <summary>Lapide. Quando true, <see cref="Dados"/> pode vir vazio.</summary>
    public bool Excluido { get; init; }

    /// <summary>
    /// As colunas de negocio da linha. As FKs chegam aqui ja traduzidas para o
    /// <c>sync_id</c> da linha referenciada -- o servidor nunca ve o <c>id</c>
    /// INTEGER local, que significa coisas diferentes em cada aparelho.
    /// </summary>
    public JsonElement Dados { get; init; }
}

/// <summary>Corpo de <c>POST /sync/enviar</c>.</summary>
public sealed record EnviarRequisicao
{
    /// <summary>Identificador do aparelho, para nao devolver a ele o que ele mesmo subiu.</summary>
    public string? Aparelho { get; init; }

    public List<Mudanca> Mudancas { get; init; } = [];
}

/// <summary>Uma linha que o servidor recusou, com o motivo.</summary>
public sealed record Recusa
{
    public required string Tabela { get; init; }
    public required string SyncId { get; init; }
    public required string Motivo { get; init; }
}

public sealed record EnviarResposta
{
    /// <summary>Cursor que o cliente deve guardar: tudo deste envio ficou aqui.</summary>
    public required long Cursor { get; init; }

    public required int Aceitas { get; init; }

    /// <summary>Linhas rejeitadas por formato ou tabela desconhecida.</summary>
    public List<Recusa> Recusadas { get; init; } = [];

    /// <summary>
    /// Linhas em que o servidor tinha versao mais nova e ficou com a dele.
    /// Vem com o conteudo do servidor justamente para o app poder se alinhar
    /// sem esperar o proximo pull.
    /// </summary>
    public List<Mudanca> Conflitos { get; init; } = [];
}

public sealed record ReceberResposta
{
    public List<Mudanca> Mudancas { get; init; } = [];

    /// <summary>Novo cursor a guardar. Só avance depois de aplicar tudo.</summary>
    public required long Cursor { get; init; }

    /// <summary>Quando true, chame de novo: a pagina encheu.</summary>
    public required bool TemMais { get; init; }
}
