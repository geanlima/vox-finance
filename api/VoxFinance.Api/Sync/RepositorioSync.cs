using System.Text.Json;
using Npgsql;
using NpgsqlTypes;

namespace VoxFinance.Api.Sync;

/// <summary>Acesso ao Postgres: o envio e o recebimento de mudancas.</summary>
public sealed class RepositorioSync(NpgsqlDataSource fonte)
{
    /// <summary>Teto de linhas por pagina de pull.</summary>
    public const int LimiteMaximo = 1000;

    /// <summary>
    /// Grava um lote de mudancas e devolve o cursor em que elas ficaram.
    /// </summary>
    /// <remarks>
    /// Tudo numa transacao, e o <c>relogio</c> da conta e incrementado uma vez
    /// para o lote inteiro: ou o envio todo aparece para os outros aparelhos,
    /// ou nenhuma parte dele aparece. Um lote meio aplicado deixaria um
    /// lancamento apontando para um cartao que o outro aparelho ainda nao tem.
    /// </remarks>
    public async Task<EnviarResposta> EnviarAsync(
        string usuarioId,
        string? email,
        EnviarRequisicao req,
        CancellationToken ct)
    {
        await using var conn = await fonte.OpenConnectionAsync(ct);
        await using var tx = await conn.BeginTransactionAsync(ct);

        await GarantirContaAsync(conn, usuarioId, email, ct);
        var cursor = await ProximoRelogioAsync(conn, usuarioId, ct);

        var recusadas = new List<Recusa>();
        var conflitos = new List<Mudanca>();
        var aceitas = 0;

        foreach (var m in req.Mudancas)
        {
            if (!TabelasPermitidas.Aceita(m.Tabela))
            {
                recusadas.Add(new Recusa
                {
                    Tabela = m.Tabela,
                    SyncId = m.SyncId,
                    Motivo = "tabela fora da lista de sincronizacao",
                });
                continue;
            }

            if (!Guid.TryParse(m.SyncId, out var syncId))
            {
                // Validado aqui, antes do banco: um uuid malformado abortaria a
                // transacao inteira e levaria o lote bom junto.
                recusadas.Add(new Recusa
                {
                    Tabela = m.Tabela,
                    SyncId = m.SyncId,
                    Motivo = "sync_id nao e um UUID",
                });
                continue;
            }

            if (m.Versao <= 0)
            {
                recusadas.Add(new Recusa
                {
                    Tabela = m.Tabela,
                    SyncId = m.SyncId,
                    Motivo = "versao ausente ou invalida",
                });
                continue;
            }

            var dados = m.Dados.ValueKind == JsonValueKind.Undefined
                ? "{}"
                : m.Dados.GetRawText();

            var aceito = await GravarAsync(
                conn, usuarioId, m, syncId, dados, cursor, req.Aparelho, ct);

            await RegistrarHistoricoAsync(
                conn, usuarioId, m, syncId, dados, req.Aparelho, aceito, ct);

            if (aceito)
            {
                aceitas++;
            }
            else
            {
                // O servidor tinha versao mais nova. Devolvemos a dele junto,
                // para o app se alinhar sem esperar o proximo pull.
                var atual = await LerAsync(conn, usuarioId, m.Tabela, syncId, ct);
                if (atual is not null) conflitos.Add(atual);
            }
        }

        await tx.CommitAsync(ct);

        return new EnviarResposta
        {
            Cursor = cursor,
            Aceitas = aceitas,
            Recusadas = recusadas,
            Conflitos = conflitos,
        };
    }

    /// <summary>
    /// Devolve o que mudou depois de <paramref name="cursor"/>.
    /// </summary>
    /// <remarks>
    /// A paginacao nunca corta um envio no meio. Todas as linhas de um mesmo
    /// envio compartilham o <c>seq</c>; se metade delas entrasse na pagina e o
    /// cursor avancasse, a outra metade ficaria para tras para sempre, porque a
    /// consulta seguinte usa <c>seq &gt; cursor</c>. Entao, quando a pagina
    /// enche, as linhas do ultimo <c>seq</c> sao descartadas e ficam inteiras
    /// para a proxima chamada.
    /// </remarks>
    public async Task<ReceberResposta> ReceberAsync(
        string usuarioId,
        long cursor,
        int limite,
        string? exceroAparelho,
        CancellationToken ct)
    {
        limite = Math.Clamp(limite, 1, LimiteMaximo);

        await using var conn = await fonte.OpenConnectionAsync(ct);

        var linhas = await LerDesdeAsync(
            conn, usuarioId, cursor, limite + 1, exceroAparelho, ct);

        var temMais = linhas.Count > limite;
        if (!temMais)
        {
            return new ReceberResposta
            {
                Mudancas = linhas.Select(l => l.Mudanca).ToList(),
                Cursor = linhas.Count == 0 ? cursor : linhas[^1].Seq,
                TemMais = false,
            };
        }

        var seqIncompleto = linhas[limite].Seq;
        var completas = linhas.Where(l => l.Seq != seqIncompleto).ToList();

        if (completas.Count == 0)
        {
            // Um unico envio maior que a pagina: devolve esse envio inteiro,
            // passando do limite de proposito. Melhor uma resposta grande que
            // um cliente travado sem conseguir avancar o cursor.
            var grupo = await LerSeqAsync(
                conn, usuarioId, seqIncompleto, exceroAparelho, ct);

            return new ReceberResposta
            {
                Mudancas = grupo.Select(l => l.Mudanca).ToList(),
                Cursor = seqIncompleto,
                TemMais = true,
            };
        }

        return new ReceberResposta
        {
            Mudancas = completas.Select(l => l.Mudanca).ToList(),
            Cursor = completas[^1].Seq,
            TemMais = true,
        };
    }

    // ------------------------------------------------------------------
    // internos
    // ------------------------------------------------------------------

    private static async Task GarantirContaAsync(
        NpgsqlConnection conn, string usuarioId, string? email, CancellationToken ct)
    {
        await using var cmd = new NpgsqlCommand(
            """
            insert into contas (usuario_id, email)
            values (@u, @e)
            on conflict (usuario_id) do update
                set visto_em = now(),
                    email = coalesce(excluded.email, contas.email)
            """, conn);
        cmd.Parameters.AddWithValue("u", usuarioId);
        cmd.Parameters.AddWithValue("e", (object?)email ?? DBNull.Value);
        await cmd.ExecuteNonQueryAsync(ct);
    }

    private static async Task<long> ProximoRelogioAsync(
        NpgsqlConnection conn, string usuarioId, CancellationToken ct)
    {
        // O UPDATE trava a linha da conta ate o commit, serializando os envios
        // desta pessoa. E o que garante que o cursor nao tenha buracos.
        await using var cmd = new NpgsqlCommand(
            """
            update contas
               set relogio = relogio + 1,
                   visto_em = now()
             where usuario_id = @u
            returning relogio
            """, conn);
        cmd.Parameters.AddWithValue("u", usuarioId);
        return (long)(await cmd.ExecuteScalarAsync(ct))!;
    }

    private static async Task<bool> GravarAsync(
        NpgsqlConnection conn,
        string usuarioId,
        Mudanca m,
        Guid syncId,
        string dados,
        long seq,
        string? aparelho,
        CancellationToken ct)
    {
        await using var cmd = new NpgsqlCommand(
            """
            insert into registros
                (usuario_id, tabela, sync_id, versao, excluido, dados, seq, aparelho)
            values (@u, @t, @s, @v, @x, @d, @q, @a)
            on conflict (usuario_id, tabela, sync_id) do update
                set versao      = excluded.versao,
                    excluido    = excluded.excluido,
                    dados       = excluded.dados,
                    seq         = excluded.seq,
                    aparelho    = excluded.aparelho,
                    recebido_em = now()
              where registros.versao <= excluded.versao
            returning 1
            """, conn);
        cmd.Parameters.AddWithValue("u", usuarioId);
        cmd.Parameters.AddWithValue("t", m.Tabela);
        cmd.Parameters.AddWithValue("s", syncId);
        cmd.Parameters.AddWithValue("v", m.Versao);
        cmd.Parameters.AddWithValue("x", m.Excluido);
        cmd.Parameters.Add(new NpgsqlParameter("d", NpgsqlDbType.Jsonb) { Value = dados });
        cmd.Parameters.AddWithValue("q", seq);
        cmd.Parameters.AddWithValue("a", (object?)aparelho ?? DBNull.Value);

        // Sem linha de retorno = o WHERE barrou: o servidor tem versao mais nova.
        return await cmd.ExecuteScalarAsync(ct) is not null;
    }

    private static async Task RegistrarHistoricoAsync(
        NpgsqlConnection conn,
        string usuarioId,
        Mudanca m,
        Guid syncId,
        string dados,
        string? aparelho,
        bool aceito,
        CancellationToken ct)
    {
        await using var cmd = new NpgsqlCommand(
            """
            insert into registros_historico
                (usuario_id, tabela, sync_id, versao, excluido, dados, aparelho, aceito)
            values (@u, @t, @s, @v, @x, @d, @a, @ok)
            """, conn);
        cmd.Parameters.AddWithValue("u", usuarioId);
        cmd.Parameters.AddWithValue("t", m.Tabela);
        cmd.Parameters.AddWithValue("s", syncId);
        cmd.Parameters.AddWithValue("v", m.Versao);
        cmd.Parameters.AddWithValue("x", m.Excluido);
        cmd.Parameters.Add(new NpgsqlParameter("d", NpgsqlDbType.Jsonb) { Value = dados });
        cmd.Parameters.AddWithValue("a", (object?)aparelho ?? DBNull.Value);
        cmd.Parameters.AddWithValue("ok", aceito);
        await cmd.ExecuteNonQueryAsync(ct);
    }

    private static async Task<Mudanca?> LerAsync(
        NpgsqlConnection conn,
        string usuarioId,
        string tabela,
        Guid syncId,
        CancellationToken ct)
    {
        await using var cmd = new NpgsqlCommand(
            """
            select tabela, sync_id, versao, excluido, dados
              from registros
             where usuario_id = @u and tabela = @t and sync_id = @s
            """, conn);
        cmd.Parameters.AddWithValue("u", usuarioId);
        cmd.Parameters.AddWithValue("t", tabela);
        cmd.Parameters.AddWithValue("s", syncId);

        await using var r = await cmd.ExecuteReaderAsync(ct);
        return await r.ReadAsync(ct) ? Montar(r) : null;
    }

    private sealed record LinhaSeq(Mudanca Mudanca, long Seq);

    private static async Task<List<LinhaSeq>> LerDesdeAsync(
        NpgsqlConnection conn,
        string usuarioId,
        long cursor,
        int limite,
        string? exceroAparelho,
        CancellationToken ct)
    {
        await using var cmd = new NpgsqlCommand(
            """
            select tabela, sync_id, versao, excluido, dados, seq
              from registros
             where usuario_id = @u
               and seq > @c
               and (@a::text is null or aparelho is distinct from @a)
             order by seq, tabela, sync_id
             limit @l
            """, conn);
        cmd.Parameters.AddWithValue("u", usuarioId);
        cmd.Parameters.AddWithValue("c", cursor);
        cmd.Parameters.AddWithValue("a", (object?)exceroAparelho ?? DBNull.Value);
        cmd.Parameters.AddWithValue("l", limite);
        return await LerTodasAsync(cmd, ct);
    }

    private static async Task<List<LinhaSeq>> LerSeqAsync(
        NpgsqlConnection conn,
        string usuarioId,
        long seq,
        string? exceroAparelho,
        CancellationToken ct)
    {
        await using var cmd = new NpgsqlCommand(
            """
            select tabela, sync_id, versao, excluido, dados, seq
              from registros
             where usuario_id = @u
               and seq = @q
               and (@a::text is null or aparelho is distinct from @a)
             order by tabela, sync_id
            """, conn);
        cmd.Parameters.AddWithValue("u", usuarioId);
        cmd.Parameters.AddWithValue("q", seq);
        cmd.Parameters.AddWithValue("a", (object?)exceroAparelho ?? DBNull.Value);
        return await LerTodasAsync(cmd, ct);
    }

    private static async Task<List<LinhaSeq>> LerTodasAsync(
        NpgsqlCommand cmd, CancellationToken ct)
    {
        var lista = new List<LinhaSeq>();
        await using var r = await cmd.ExecuteReaderAsync(ct);
        while (await r.ReadAsync(ct))
        {
            lista.Add(new LinhaSeq(Montar(r), r.GetInt64(5)));
        }
        return lista;
    }

    private static Mudanca Montar(NpgsqlDataReader r) => new()
    {
        Tabela = r.GetString(0),
        SyncId = r.GetGuid(1).ToString(),
        Versao = r.GetInt64(2),
        Excluido = r.GetBoolean(3),
        Dados = JsonDocument.Parse(r.GetString(4)).RootElement.Clone(),
    };
}
