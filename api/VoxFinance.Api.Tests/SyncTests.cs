using System.Text.Json;
using VoxFinance.Api.Sync;

namespace VoxFinance.Api.Tests;

[Collection(BancoCollection.Nome)]
public sealed class SyncTests(BancoFixture banco)
{
    private static JsonElement Dados(object o) => JsonSerializer.SerializeToElement(o);

    private static Mudanca Lancamento(
        string syncId,
        long versao,
        double valor = 10,
        string descricao = "Mercado",
        bool excluido = false) => new()
    {
        Tabela = "lancamentos",
        SyncId = syncId,
        Versao = versao,
        Excluido = excluido,
        Dados = Dados(new { valor, descricao, pago = 1 }),
    };

    // -----------------------------------------------------------------
    // caminho basico
    // -----------------------------------------------------------------

    [Fact]
    public async Task Envio_grava_e_devolve_o_cursor()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        var r = await repo.EnviarAsync(uid, "a@b.com", new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000)],
        }, default);

        Assert.Equal(1, r.Aceitas);
        Assert.Empty(r.Recusadas);
        Assert.Empty(r.Conflitos);
        Assert.Equal(1, r.Cursor);
    }

    [Fact]
    public async Task Outro_aparelho_recebe_o_que_foi_enviado()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var id = Guid.NewGuid().ToString();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(id, 1000, 42.5, "Padaria")],
        }, default);

        var r = await repo.ReceberAsync(uid, 0, 100, "navegador", default);

        var m = Assert.Single(r.Mudancas);
        Assert.Equal("lancamentos", m.Tabela);
        Assert.Equal(id, m.SyncId);
        Assert.Equal(42.5, m.Dados.GetProperty("valor").GetDouble());
        Assert.Equal("Padaria", m.Dados.GetProperty("descricao").GetString());
        Assert.False(r.TemMais);
        Assert.Equal(1, r.Cursor);
    }

    [Fact]
    public async Task Cursor_entregue_nao_volta_na_chamada_seguinte()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000)],
        }, default);

        var primeira = await repo.ReceberAsync(uid, 0, 100, "navegador", default);
        var segunda = await repo.ReceberAsync(
            uid, primeira.Cursor, 100, "navegador", default);

        Assert.Single(primeira.Mudancas);
        Assert.Empty(segunda.Mudancas);
        Assert.Equal(primeira.Cursor, segunda.Cursor);
    }

    [Fact]
    public async Task Aparelho_nao_recebe_de_volta_o_que_ele_mesmo_subiu()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000)],
        }, default);

        var doCelular = await repo.ReceberAsync(uid, 0, 100, "celular", default);
        var doNavegador = await repo.ReceberAsync(uid, 0, 100, "navegador", default);

        Assert.Empty(doCelular.Mudancas);
        Assert.Single(doNavegador.Mudancas);
    }

    // -----------------------------------------------------------------
    // conflito
    // -----------------------------------------------------------------

    [Fact]
    public async Task Versao_mais_nova_substitui_a_anterior()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var id = Guid.NewGuid().ToString();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(id, 1000, 10, "Antigo")],
        }, default);

        var r = await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "navegador",
            Mudancas = [Lancamento(id, 2000, 20, "Novo")],
        }, default);

        Assert.Equal(1, r.Aceitas);
        Assert.Empty(r.Conflitos);

        var lido = await repo.ReceberAsync(uid, 0, 100, "celular", default);
        var m = Assert.Single(lido.Mudancas);
        Assert.Equal("Novo", m.Dados.GetProperty("descricao").GetString());
        Assert.Equal(2000, m.Versao);
    }

    [Fact]
    public async Task Versao_mais_antiga_e_recusada_e_volta_como_conflito()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var id = Guid.NewGuid().ToString();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "navegador",
            Mudancas = [Lancamento(id, 5000, 50, "Do navegador")],
        }, default);

        // O celular estava offline e manda uma edicao mais velha.
        var r = await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(id, 1000, 10, "Do celular, atrasado")],
        }, default);

        Assert.Equal(0, r.Aceitas);

        // O conflito traz o conteudo do servidor junto: e isso que permite ao
        // app se alinhar na hora, sem esperar o proximo pull.
        var c = Assert.Single(r.Conflitos);
        Assert.Equal("Do navegador", c.Dados.GetProperty("descricao").GetString());
        Assert.Equal(5000, c.Versao);
    }

    [Fact]
    public async Task Mesma_versao_e_aceita_para_reenvio_ser_idempotente()
    {
        // O app pode reenviar um lote cujo ACK se perdeu na rede. Reenviar a
        // mesma versao nao pode virar conflito, senao o sync empacaria.
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var id = Guid.NewGuid().ToString();
        var lote = new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(id, 1000)],
        };

        await repo.EnviarAsync(uid, null, lote, default);
        var r = await repo.EnviarAsync(uid, null, lote, default);

        Assert.Equal(1, r.Aceitas);
        Assert.Empty(r.Conflitos);
    }

    // -----------------------------------------------------------------
    // exclusao
    // -----------------------------------------------------------------

    [Fact]
    public async Task Lapide_propaga_a_exclusao()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var id = Guid.NewGuid().ToString();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(id, 1000)],
        }, default);

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(id, 2000, excluido: true)],
        }, default);

        var r = await repo.ReceberAsync(uid, 0, 100, "navegador", default);
        var m = Assert.Single(r.Mudancas);
        Assert.True(m.Excluido);
    }

    // -----------------------------------------------------------------
    // recusas que nao podem derrubar o lote
    // -----------------------------------------------------------------

    [Fact]
    public async Task Tabela_fora_da_lista_e_recusada_sem_levar_o_lote()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var bom = Guid.NewGuid().ToString();

        var r = await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas =
            [
                Lancamento(bom, 1000),
                new Mudanca
                {
                    Tabela = "tabela_que_nao_existe",
                    SyncId = Guid.NewGuid().ToString(),
                    Versao = 1000,
                    Dados = Dados(new { x = 1 }),
                },
            ],
        }, default);

        Assert.Equal(1, r.Aceitas);
        var recusa = Assert.Single(r.Recusadas);
        Assert.Equal("tabela_que_nao_existe", recusa.Tabela);
    }

    [Fact]
    public async Task Uuid_malformado_e_recusado_sem_abortar_a_transacao()
    {
        // Este e o motivo de validar em C# antes de tocar o banco: um uuid
        // invalido no parametro abortaria a transacao e levaria o lote bom.
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var bom = Guid.NewGuid().ToString();

        var r = await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = [Lancamento(bom, 1000), Lancamento("nao-sou-uuid", 1000)],
        }, default);

        Assert.Equal(1, r.Aceitas);
        Assert.Single(r.Recusadas);

        var lido = await repo.ReceberAsync(uid, 0, 100, "navegador", default);
        Assert.Equal(bom, Assert.Single(lido.Mudancas).SyncId);
    }

    [Fact]
    public async Task Versao_zerada_e_recusada()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        var r = await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Mudancas = [Lancamento(Guid.NewGuid().ToString(), 0)],
        }, default);

        Assert.Equal(0, r.Aceitas);
        Assert.Single(r.Recusadas);
    }

    // -----------------------------------------------------------------
    // paginacao
    // -----------------------------------------------------------------

    [Fact]
    public async Task Paginacao_nao_parte_um_envio_no_meio()
    {
        // Todas as linhas de um envio compartilham o seq. Se metade entrasse
        // na pagina e o cursor avancasse, a outra metade ficaria perdida para
        // sempre, porque a consulta seguinte usa `seq > cursor`.
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        var lote = Enumerable.Range(0, 10)
            .Select(i => Lancamento(Guid.NewGuid().ToString(), 1000 + i, i))
            .ToList();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Aparelho = "celular",
            Mudancas = lote,
        }, default);

        var r = await repo.ReceberAsync(uid, 0, 3, "navegador", default);

        // Passa do limite de 3 de proposito: melhor uma resposta grande que um
        // cliente travado, sem conseguir avancar o cursor.
        Assert.Equal(10, r.Mudancas.Count);
        Assert.Equal(1, r.Cursor);

        var seguinte = await repo.ReceberAsync(uid, r.Cursor, 3, "navegador", default);
        Assert.Empty(seguinte.Mudancas);
    }

    [Fact]
    public async Task Paginacao_corta_entre_envios_e_sinaliza_que_tem_mais()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        for (var i = 0; i < 4; i++)
        {
            await repo.EnviarAsync(uid, null, new EnviarRequisicao
            {
                Aparelho = "celular",
                Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000 + i, i)],
            }, default);
        }

        var pagina = await repo.ReceberAsync(uid, 0, 2, "navegador", default);
        Assert.Equal(2, pagina.Mudancas.Count);
        Assert.True(pagina.TemMais);
        Assert.Equal(2, pagina.Cursor);

        var resto = await repo.ReceberAsync(uid, pagina.Cursor, 10, "navegador", default);
        Assert.Equal(2, resto.Mudancas.Count);
        Assert.False(resto.TemMais);
    }

    // -----------------------------------------------------------------
    // isolamento entre contas
    // -----------------------------------------------------------------

    [Fact]
    public async Task Uma_conta_nunca_ve_o_dado_da_outra()
    {
        var a = BancoFixture.NovoUsuario();
        var b = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        await repo.EnviarAsync(a, null, new EnviarRequisicao
        {
            Aparelho = "celular-a",
            Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000, 999, "Da conta A")],
        }, default);

        var deB = await repo.ReceberAsync(b, 0, 100, null, default);
        Assert.Empty(deB.Mudancas);
    }

    [Fact]
    public async Task O_cursor_de_uma_conta_nao_mexe_no_da_outra()
    {
        var a = BancoFixture.NovoUsuario();
        var b = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        // Tres envios de A nao podem empurrar o cursor de B para 3: o contador
        // e por pessoa justamente para isso.
        for (var i = 0; i < 3; i++)
        {
            await repo.EnviarAsync(a, null, new EnviarRequisicao
            {
                Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000 + i)],
            }, default);
        }

        var rb = await repo.EnviarAsync(b, null, new EnviarRequisicao
        {
            Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000)],
        }, default);

        Assert.Equal(1, rb.Cursor);
    }

    // -----------------------------------------------------------------
    // historico
    // -----------------------------------------------------------------

    [Fact]
    public async Task Historico_guarda_a_versao_recusada_tambem()
    {
        // O ponto do historico: "a mais nova ganha" pode descartar um
        // lancamento digitado offline. Sem este registro nao haveria como
        // saber nem como recuperar.
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();
        var id = Guid.NewGuid().ToString();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Mudancas = [Lancamento(id, 5000, 50, "Vencedora")],
        }, default);

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Mudancas = [Lancamento(id, 1000, 10, "Perdedora")],
        }, default);

        await using var cmd = banco.Fonte.CreateCommand(
            """
            select versao, aceito, dados->>'descricao' as descricao
              from registros_historico
             where usuario_id = @u and sync_id = @s
             order by versao
            """);
        cmd.Parameters.AddWithValue("u", uid);
        cmd.Parameters.AddWithValue("s", Guid.Parse(id));

        var linhas = new List<(long versao, bool aceito, string? descricao)>();
        await using var r = await cmd.ExecuteReaderAsync();
        while (await r.ReadAsync())
        {
            linhas.Add((r.GetInt64(0), r.GetBoolean(1), r.GetString(2)));
        }

        Assert.Equal(2, linhas.Count);
        Assert.Equal((1000, false, "Perdedora"), linhas[0]);
        Assert.Equal((5000, true, "Vencedora"), linhas[1]);
    }

    [Fact]
    public async Task View_tipada_expoe_o_jsonb_para_consulta_em_sql()
    {
        var uid = BancoFixture.NovoUsuario();
        var repo = banco.Repo();

        await repo.EnviarAsync(uid, null, new EnviarRequisicao
        {
            Mudancas = [Lancamento(Guid.NewGuid().ToString(), 1000, 77.5, "Via view")],
        }, default);

        await using var cmd = banco.Fonte.CreateCommand(
            "select (dados->>'valor')::numeric from v_lancamentos where usuario_id = @u");
        cmd.Parameters.AddWithValue("u", uid);

        Assert.Equal(77.5m, Assert.IsType<decimal>(await cmd.ExecuteScalarAsync()));
    }
}
