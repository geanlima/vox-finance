using System.Text.Json;
using VoxFinance.Api.Sync;
using Xunit;

namespace VoxFinance.Api.Tests;

/// <summary>
/// O outro lado de <c>test/sync/contrato_json_test.dart</c>: os literais JSON
/// aqui sao os mesmos de la, copiados de proposito.
///
/// Por que um teste so de formato: um nome de campo divergente entre o Dart e
/// o C# nao da erro em lugar nenhum. O corpo chega, o campo nao casa, `dados`
/// fica vazio, e a linha e gravada sem valor. O usuario descobre olhando o
/// extrato semanas depois. Teste de unidade de um lado so nunca pega isso.
///
/// A opcao <see cref="JsonSerializerDefaults.Web"/> e a mesma que a minimal
/// API usa, entao o que passa aqui e o que o endpoint faz.
/// </summary>
public class ContratoJsonTests
{
    private static readonly JsonSerializerOptions ComoNaWeb =
        new(JsonSerializerDefaults.Web);

    private const string CorpoEnvio = """
        {"aparelho":"ap-1","mudancas":[{"tabela":"lancamentos","syncId":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","versao":1700000000123,"excluido":false,"dados":{"valor":50.5,"descricao":"Mercado","id_conta":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","id_cartao":null}}]}
        """;

    [Fact]
    public void O_corpo_que_o_app_manda_e_entendido_campo_a_campo()
    {
        var req = JsonSerializer.Deserialize<EnviarRequisicao>(CorpoEnvio, ComoNaWeb);

        Assert.NotNull(req);
        Assert.Equal("ap-1", req!.Aparelho);
        var m = Assert.Single(req.Mudancas);
        Assert.Equal("lancamentos", m.Tabela);
        Assert.Equal("bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb", m.SyncId);
        Assert.Equal(1700000000123L, m.Versao);
        Assert.False(m.Excluido);

        // O que mais importa: `dados` nao pode chegar vazio.
        Assert.Equal(50.5, m.Dados.GetProperty("valor").GetDouble());
        Assert.Equal("Mercado", m.Dados.GetProperty("descricao").GetString());
        Assert.Equal(
            "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
            m.Dados.GetProperty("id_conta").GetString());
        Assert.Equal(JsonValueKind.Null, m.Dados.GetProperty("id_cartao").ValueKind);
    }

    [Fact]
    public void A_lapide_do_app_chega_com_dados_vazio_e_nao_nulo()
    {
        const string corpo = """
            {"aparelho":"ap-1","mudancas":[{"tabela":"conta_bancaria","syncId":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","versao":1,"excluido":true,"dados":{}}]}
            """;

        var req = JsonSerializer.Deserialize<EnviarRequisicao>(corpo, ComoNaWeb);
        var m = Assert.Single(req!.Mudancas);

        Assert.True(m.Excluido);
        Assert.Equal(JsonValueKind.Object, m.Dados.ValueKind);
        Assert.Equal("{}", m.Dados.GetRawText());
    }

    [Fact]
    public void A_resposta_do_pull_sai_com_os_nomes_que_o_app_le()
    {
        var resposta = new ReceberResposta
        {
            Cursor = 42,
            TemMais = true,
            Mudancas =
            [
                new Mudanca
                {
                    Tabela = "conta_bancaria",
                    SyncId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
                    Versao = 1700000000000L,
                    Dados = JsonDocument
                        .Parse("""{"descricao":"Itau","ativa":1}""")
                        .RootElement.Clone(),
                },
            ],
        };

        var json = JsonSerializer.Serialize(resposta, ComoNaWeb);

        // O Dart le exatamente estas chaves. `tem_mais` ou `TemMais` fariam
        // `temMais` virar false em silencio, e o app pararia de paginar.
        Assert.Equal(
            """{"mudancas":[{"tabela":"conta_bancaria","syncId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","versao":1700000000000,"excluido":false,"dados":{"descricao":"Itau","ativa":1}}],"cursor":42,"temMais":true}""",
            json);
    }

    [Fact]
    public void A_resposta_do_envio_sai_com_os_nomes_que_o_app_le()
    {
        var resposta = new EnviarResposta
        {
            Cursor = 7,
            Aceitas = 2,
            Recusadas =
            [
                new Recusa
                {
                    Tabela = "xpto",
                    SyncId = "nao-uuid",
                    Motivo = "tabela fora da lista",
                },
            ],
            Conflitos =
            [
                new Mudanca
                {
                    Tabela = "conta_bancaria",
                    SyncId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
                    Versao = 1700000009999L,
                    Dados = JsonDocument
                        .Parse("""{"descricao":"Nome do servidor"}""")
                        .RootElement.Clone(),
                },
            ],
        };

        var json = JsonSerializer.Serialize(resposta, ComoNaWeb);

        Assert.Contains("\"cursor\":7", json);
        Assert.Contains("\"aceitas\":2", json);
        Assert.Contains("\"motivo\":\"tabela fora da lista\"", json);
        // O conflito precisa sair com `dados`: e com ele que o app se alinha
        // sem esperar o proximo pull.
        Assert.Contains("\"dados\":{\"descricao\":\"Nome do servidor\"}", json);
    }

    [Fact]
    public void As_tabelas_do_app_e_as_da_api_sao_as_mesmas()
    {
        // A allowlist do servidor e a lista do app sao arquivos diferentes em
        // linguagens diferentes. Este numero e o detector mais barato de
        // divergencia; `GET /sync/tabelas` e o detector em producao.
        Assert.Equal(29, TabelasPermitidas.Nomes.Count);
        Assert.True(TabelasPermitidas.Aceita("lancamentos"));
        Assert.True(TabelasPermitidas.Aceita("investimento_cdi_config"));
        // O cardapio por foto e a mesa: tabelas novas, e as que o app mais
        // recentemente passou a subir.
        Assert.True(TabelasPermitidas.Aceita("estabelecimentos"));
        Assert.True(TabelasPermitidas.Aceita("produtos"));
        Assert.True(TabelasPermitidas.Aceita("mesas"));
        Assert.True(TabelasPermitidas.Aceita("consumo_itens"));
        Assert.False(TabelasPermitidas.Aceita("usuarios"));
        Assert.False(TabelasPermitidas.Aceita("investimento_bluminers_movimentos"));
    }
}
