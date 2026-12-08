using Npgsql;

namespace VoxFinance.Api.Sync;

/// <summary>
/// Cria o esquema no Postgres. Idempotente: roda a cada boot.
/// </summary>
public static class Esquema
{
    /// <remarks>
    /// Guardar <c>dados</c> como JSONB em vez de 25 tabelas tipadas e uma
    /// escolha de proposito: o trabalho do servidor aqui e replicar linhas, e
    /// uma coluna nova no app passaria a exigir deploy da API. As views no fim
    /// do arquivo devolvem a parte boa de ter tabela tipada -- dá para
    /// consultar e relatar em SQL normal.
    /// </remarks>
    private const string Ddl = """
        -- Uma conta por usuario do Firebase. O `relogio` e um contador
        -- monotonico por pessoa, e e ele que serve de cursor do pull.
        --
        -- Por que um contador por usuario e nao uma SEQUENCE global: com
        -- sequence, duas transacoes podem commitar fora de ordem (a de numero
        -- 99 commita depois da de 100), e um cliente que leu ate 100 nunca
        -- mais veria a 99 -- perderia um lancamento em silencio. O UPDATE
        -- deste contador trava a linha da conta, serializando os envios
        -- daquela pessoa. Para um app de financas pessoais, com dois ou tres
        -- aparelhos, isso nao custa nada e o cursor fica exato.
        create table if not exists contas (
            usuario_id   text primary key,
            email        text,
            relogio      bigint      not null default 0,
            criado_em    timestamptz not null default now(),
            visto_em     timestamptz not null default now()
        );

        -- O estado atual de cada linha.
        create table if not exists registros (
            usuario_id   text        not null
                             references contas (usuario_id) on delete cascade,
            tabela       text        not null,
            sync_id      uuid        not null,
            versao       bigint      not null,
            excluido     boolean     not null default false,
            dados        jsonb       not null default '{}'::jsonb,
            seq          bigint      not null,
            aparelho     text,
            recebido_em  timestamptz not null default now(),
            primary key (usuario_id, tabela, sync_id)
        );

        -- O pull e sempre "o que mudou depois do cursor", nesta ordem.
        create index if not exists idx_registros_cursor
            on registros (usuario_id, seq);

        -- Todas as versoes ja recebidas, aceitas ou nao.
        --
        -- Isto existe porque o dado e dinheiro. A regra de "a versao mais nova
        -- ganha" pode descartar um lancamento que alguem digitou offline, e sem
        -- este historico nao haveria como saber nem como recuperar. Tambem e o
        -- que responde "por que esse valor mudou sozinho".
        create table if not exists registros_historico (
            id           bigserial primary key,
            usuario_id   text        not null,
            tabela       text        not null,
            sync_id      uuid        not null,
            versao       bigint      not null,
            excluido     boolean     not null,
            dados        jsonb       not null,
            aparelho     text,
            aceito       boolean     not null,
            recebido_em  timestamptz not null default now()
        );

        create index if not exists idx_historico_linha
            on registros_historico (usuario_id, tabela, sync_id, recebido_em desc);
        """;

    /// <summary>
    /// Views tipadas sobre o JSONB, uma por tabela, para consulta e relatorio.
    /// Sem elas o "banco central" viraria um balde de JSON que ninguem le.
    /// </summary>
    private static string Views() => string.Join("\n", TabelasPermitidas.Nomes
        .Select(t => $"""
            create or replace view v_{t} as
                select usuario_id, sync_id, versao, recebido_em, dados
                from registros
                where tabela = '{t}' and not excluido;
            """));

    public static async Task AplicarAsync(NpgsqlDataSource fonte, CancellationToken ct = default)
    {
        await using var cmd = fonte.CreateCommand(Ddl + "\n" + Views());
        await cmd.ExecuteNonQueryAsync(ct);
    }
}
