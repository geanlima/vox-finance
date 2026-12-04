using System.Security.Claims;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;
using Npgsql;
using VoxFinance.Api.Sync;

var builder = WebApplication.CreateBuilder(args);

// ---------------------------------------------------------------------------
// Identidade: o Firebase fica so como provedor de login.
//
// A API nao emite token e nao guarda senha. Ela valida o ID token que o app ja
// obtem hoje (e-mail/senha ou Google) e usa o `uid` como dono das linhas. Nao
// precisa de chave de service account no servidor: a validacao e feita contra
// as chaves publicas do Google, que o handler busca sozinho pelo discovery.
// ---------------------------------------------------------------------------
var projeto = builder.Configuration["Firebase:ProjetoId"]
              ?? Environment.GetEnvironmentVariable("VOX_FIREBASE_PROJETO")
              // O id vem do `project_id` em android/app/google-services.json,
              // que e o que o app usa em runtime -- nao do nome do projeto nem
              // de lib/firebase_options.dart, que hoje diverge dele.
              ?? "aplicativo-vox-finance";

builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(opcoes =>
    {
        opcoes.Authority = $"https://securetoken.google.com/{projeto}";
        opcoes.Audience = projeto;

        // Deixa `sub` como `sub` em vez de traduzir para o nome longo do
        // WS-Federation; e o uid do Firebase que queremos ler direto.
        opcoes.MapInboundClaims = false;

        opcoes.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = $"https://securetoken.google.com/{projeto}",
            ValidateAudience = true,
            ValidAudience = projeto,
            ValidateLifetime = true,
            NameClaimType = "sub",
        };
    });

builder.Services.AddAuthorization();

// ---------------------------------------------------------------------------
// CORS, so quando configurado.
//
// Servindo web e API sob o mesmo host -- que e o desenho no servidor, com o
// nginx na frente dos dois -- nao ha origem cruzada e este bloco fica fora do
// pipeline inteiro.
//
// Rodando local e diferente: a web do Flutter sobe em
// `http://localhost:<porta>` e a API em `http://localhost:8080`. Porta
// diferente ja e outra origem. E como o cliente manda `Authorization:
// Bearer`, que e header customizado, toda chamada dispara um preflight
// `OPTIONS` -- sem CORS o navegador barra antes de a requisicao sair, e o que
// aparece no app e um erro de rede generico.
//
// Lista explicita, nao `AllowAnyOrigin()`: com credencial e dado financeiro
// atras, qualquer pagina aberta no navegador poderia falar com a API.
// ---------------------------------------------------------------------------
var origens = (builder.Configuration["Cors:Origens"]
               ?? Environment.GetEnvironmentVariable("VOX_CORS_ORIGENS")
               ?? string.Empty)
    .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

if (origens.Length > 0)
{
    builder.Services.AddCors(opcoes => opcoes.AddDefaultPolicy(politica => politica
        .WithOrigins(origens)
        .AllowAnyHeader()
        .AllowAnyMethod()));
}

// ---------------------------------------------------------------------------
// Postgres
// ---------------------------------------------------------------------------
var conexao = builder.Configuration.GetConnectionString("Postgres")
              ?? Environment.GetEnvironmentVariable("VOX_POSTGRES")
              ?? throw new InvalidOperationException(
                  "Falta a conexao do Postgres. Defina ConnectionStrings:Postgres "
                  + "no appsettings ou a variavel de ambiente VOX_POSTGRES.");

builder.Services.AddNpgsqlDataSource(conexao);
builder.Services.AddScoped<RepositorioSync>();

var app = builder.Build();

// Esquema aplicado no boot: e idempotente e evita ter de rodar migration a mao.
using (var escopo = app.Services.CreateScope())
{
    var fonte = escopo.ServiceProvider.GetRequiredService<NpgsqlDataSource>();
    await Esquema.AplicarAsync(fonte);
}

// Antes da autenticacao de proposito: um preflight `OPTIONS` chega sem
// `Authorization`, e se a autorizacao rodasse primeiro ele voltaria 401 sem
// os cabecalhos de CORS -- o navegador entao esconderia a chamada real.
if (origens.Length > 0) app.UseCors();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/saude", () => Results.Ok(new { estado = "ok", projeto }))
   .AllowAnonymous();

// O app confere no boot se a lista dele bate com a do servidor. Sem isso, uma
// tabela nova no app subiria e seria recusada em silencio a cada sync.
app.MapGet("/sync/tabelas", () => Results.Ok(TabelasPermitidas.Nomes))
   .RequireAuthorization();

app.MapPost("/sync/enviar", async (
        EnviarRequisicao req,
        ClaimsPrincipal quem,
        RepositorioSync repo,
        CancellationToken ct) =>
    {
        var uid = Uid(quem);
        if (uid is null) return Results.Unauthorized();

        if (req.Mudancas.Count > RepositorioSync.LimiteMaximo)
        {
            return Results.BadRequest(new
            {
                erro = $"lote acima do limite de {RepositorioSync.LimiteMaximo} linhas",
            });
        }

        var r = await repo.EnviarAsync(uid, quem.FindFirst("email")?.Value, req, ct);
        return Results.Ok(r);
    })
   .RequireAuthorization();

app.MapGet("/sync/receber", async (
        ClaimsPrincipal quem,
        RepositorioSync repo,
        CancellationToken ct,
        long cursor = 0,
        int limite = 500,
        string? aparelho = null) =>
    {
        var uid = Uid(quem);
        if (uid is null) return Results.Unauthorized();

        // `aparelho` serve para o aparelho nao receber de volta o que ele mesmo
        // acabou de subir.
        var r = await repo.ReceberAsync(uid, cursor, limite, aparelho, ct);
        return Results.Ok(r);
    })
   .RequireAuthorization();

app.Run();

// O uid do Firebase. `sub` e `user_id` carregam o mesmo valor; aceitamos os
// dois para nao depender de qual deles o SDK do cliente mandou.
static string? Uid(ClaimsPrincipal quem) =>
    quem.FindFirst("user_id")?.Value
    ?? quem.FindFirst("sub")?.Value
    ?? quem.FindFirst(ClaimTypes.NameIdentifier)?.Value;
