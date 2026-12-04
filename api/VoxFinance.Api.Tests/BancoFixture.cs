using Npgsql;
using VoxFinance.Api.Sync;

namespace VoxFinance.Api.Tests;

/// <summary>
/// Postgres de verdade para os testes. Nao ha mock aqui de proposito: o que
/// precisa de prova e justamente o SQL -- a guarda de versao no upsert, o
/// contador que serve de cursor e a paginacao que nao parte um lote.
/// </summary>
public sealed class BancoFixture : IAsyncLifetime
{
    private const string ConexaoPadrao =
        "Host=localhost;Database=vox_finance;Username=vox;Password=vox_dev";

    public NpgsqlDataSource Fonte { get; private set; } = null!;

    public async Task InitializeAsync()
    {
        var conexao = Environment.GetEnvironmentVariable("VOX_POSTGRES_TEST")
                      ?? ConexaoPadrao;

        Fonte = NpgsqlDataSource.Create(conexao);

        try
        {
            await Esquema.AplicarAsync(Fonte);
        }
        catch (Exception e)
        {
            // Falha ruidosa de proposito. Pular em silencio deixaria a suite
            // verde sem ter exercitado nada -- pior que falhar.
            throw new InvalidOperationException(
                "Postgres indisponivel para os testes. Suba com "
                + "`docker compose up -d postgres` na pasta api/, ou aponte "
                + "VOX_POSTGRES_TEST para outro banco. Conexao tentada: "
                + conexao, e);
        }
    }

    public async Task DisposeAsync() => await Fonte.DisposeAsync();

    public RepositorioSync Repo() => new(Fonte);

    /// <summary>Um dono novo por teste, para um nao ver o dado do outro.</summary>
    public static string NovoUsuario() => $"uid-teste-{Guid.NewGuid():N}";
}

[CollectionDefinition(Nome)]
public sealed class BancoCollection : ICollectionFixture<BancoFixture>
{
    public const string Nome = "postgres";
}
