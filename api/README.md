# VoxFinance.Api

Servidor de sincronizacao do app. Guarda um banco central no Postgres e
replica linha por linha com o SQLite de cada aparelho.

## O que ele e e o que ele nao e

O app **nao** consulta esta API para desenhar tela. O SQLite local continua
sendo a fonte de verdade da interface, e as ~689 queries SQL do app seguem
intactas. Esta API so troca linhas alteradas, para que celular e navegador
cheguem ao mesmo estado. E por isso que o app funciona igual sem rede.

## Identidade

O Firebase ficou no projeto **apenas como provedor de login**. A API nao emite
token e nao guarda senha: ela valida o ID token que o app ja obtem hoje
(e-mail/senha ou Google) contra as chaves publicas do Google, e usa o `uid`
como dono de cada linha. Nao e preciso instalar chave de service account no
servidor.

## Rodando a pilha inteira

Postgres e API, os dois em container:

```sh
docker compose up -d --build
```

A API sobe em `http://localhost:8080` e o Postgres em `localhost:5432`. O
esquema e aplicado no boot da API, entao nao ha migration a rodar a mao.

```sh
curl http://localhost:8080/saude
docker compose logs -f api
docker compose down          # para tudo, mantendo os dados
docker compose down -v       # apaga tambem o volume do banco
```

## Rodando a API fora do container

Util para depurar com breakpoint. Sobe so o banco e roda a API na maquina:

```sh
docker compose up -d postgres
export VOX_POSTGRES="Host=localhost;Database=vox_finance;Username=vox;Password=vox_dev"
dotnet run --project VoxFinance.Api
```

Note o `Host`: dentro da rede do compose o banco se chama `postgres`; de fora,
`localhost`.

## Configuracao

| Variavel | Para que serve | Padrao |
|---|---|---|
| `VOX_POSTGRES` | Conexao do Postgres | sem padrao, obrigatoria |
| `VOX_FIREBASE_PROJETO` | Id do projeto Firebase | `aplicativo-vox-finance` |
| `VOX_CORS_ORIGENS` | Origens que a web pode usar, separadas por virgula | vazio, e entao nao ha CORS |

O id do projeto e o `project_id` de `android/app/google-services.json`, que
e o que o app usa em runtime. Atencao: `lib/firebase_options.dart` hoje diz
`vox-finance`, que **nao** e o projeto real -- um token emitido la tem
`aud: aplicativo-vox-finance`, e a API recusa qualquer outro valor com 401.

A senha no `docker-compose.yml` e de desenvolvimento local. Em producao ela sai
de variavel de ambiente ou do gerenciador de segredos da hospedagem -- nunca do
arquivo versionado.

### CORS

Vazio, o middleware de CORS nem entra no pipeline. E o caso do servidor, onde
o nginx serve a web e faz proxy da API sob o mesmo host: mesma origem, CORS
nao existe.

Local e diferente. A web sobe em `localhost:5000` e a API em `localhost:8080`,
e porta diferente ja e outra origem para o navegador. Como o cliente manda
`Authorization: Bearer`, que e header customizado, **toda** chamada dispara um
preflight `OPTIONS` antes -- sem CORS o navegador barra ali, e no app isso
aparece so como erro de rede.

A lista e explicita, nunca `AllowAnyOrigin()`: ha dado financeiro e credencial
atras dessa API.

## Ponta a ponta na maquina local

### 1. Subir API e banco

```powershell
cd api
docker compose up -d --build
curl http://localhost:8080/saude
```

Esperado: `{"estado":"ok","projeto":"aplicativo-vox-finance"}`. O esquema e
aplicado no boot da API -- 3 tabelas e as 25 views `v_<tabela>`, uma por
tabela da allowlist. Nao ha migration a rodar a mao.

Para acompanhar: `docker compose logs -f api`.

### 2. Apontar o app

O app **nasce com o sync desligado**: sem `VOX_SYNC_API` ele roda como sempre
rodou, banco local e zero rede. Ligar e decisao de build.

Use o entrypoint padrao, `lib/main.dart`, sem `-t`. **`lib/main_v1.dart` nao
e entrypoint**: ele so declara o widget `VoxFinanceApp` e nao tem `main()`,
entao apontar `-t` para ele falha na compilacao com `Undefined name 'main'`.

Isso nao deixa de fora a V1. `lib/main.dart` abre o `AppGatePage` da V2, que
e um desvio fino: carregando, ou tela de login, ou `VoxFinanceApp` -- a V1.

**Emulador Android** -- `10.0.2.2` e o apelido que o emulador da ao
`localhost` da maquina que o hospeda. `localhost` ali dentro seria o proprio
emulador:

```powershell
flutter run --dart-define=VOX_SYNC_API=http://10.0.2.2:8080
```

**Aparelho fisico na mesma rede Wi-Fi** -- o IP da maquina, nao `10.0.2.2`:

```powershell
flutter run --dart-define=VOX_SYNC_API=http://192.168.0.20:8080
```

O `android:usesCleartextTraffic="true"` ja esta no `AndroidManifest.xml`, que
e o que permite HTTP sem TLS. Sem ele, o Android recusaria a conexao com
"CLEARTEXT communication not permitted".

**Web, no navegador do mesmo PC:**

```powershell
flutter run -d chrome --web-port=5000 --dart-define=VOX_SYNC_API=http://localhost:8080
```

O `--web-port=5000` nao e opcional: sem ele o Flutter sorteia uma porta nova
a cada execucao, e a origem deixaria de bater com `VOX_CORS_ORIGENS` no
`docker-compose.yml`. Para usar outra porta, mude nos dois lugares.

Sem barra no fim da URL. O cliente monta os caminhos por concatenacao
(`'$base/sync/tabelas'`), entao uma barra sobrando viraria `//sync/tabelas`.

### 3. Conferir que ligou

Com o build apontado, `Sync.configurado` passa a ser `true` e a entrada de
sync aparece no drawer. Uma rodada e `await Sync.agora()`.

### Testes

Precisam do Postgres de pe, porque o que tem de ser provado e justamente o
SQL. Nao apagam nada: cada teste usa um `uid` proprio.

```powershell
cd api
docker compose up -d postgres
dotnet test VoxFinance.Api.Tests/VoxFinance.Api.Tests.csproj
```

Note o caminho do `.csproj`: nao ha `.sln` na pasta, entao `dotnet test` sem
argumento falha com `MSB1003`.

## Rotas

| Rota | Para que serve |
|---|---|
| `GET /saude` | Sem autenticacao. Diz se subiu e contra qual projeto valida token |
| `GET /sync/tabelas` | A lista de tabelas que o servidor aceita; o app confere no boot |
| `POST /sync/enviar` | Sobe um lote de linhas alteradas |
| `GET /sync/receber` | Baixa o que mudou depois de um cursor |

## Como o cursor funciona

Cada conta tem um contador proprio (`contas.relogio`). Um envio incrementa o
contador uma vez e marca **todas** as linhas daquele lote com aquele valor. O
pull pede "o que mudou depois de N".

Nao e uma `SEQUENCE` global de proposito: com sequence, duas transacoes podem
commitar fora de ordem, e um cliente que leu ate 100 nunca mais veria a 99 --
perderia um lancamento em silencio. O `UPDATE` do contador trava a linha da
conta e serializa os envios daquela pessoa.

Pela mesma razao a paginacao nunca corta um lote no meio: as linhas do ultimo
`seq` da pagina ficam inteiras para a chamada seguinte.

## Conflito

Vale a versao mais nova (`sync_versao`, epoch em ms do aparelho). Quando o
servidor ja tem versao mais nova, ele mantem a dele e devolve o conteudo junto,
no campo `conflitos`, para o app se alinhar na hora.

**Toda** versao recebida entra em `registros_historico`, aceita ou recusada.
Isso existe porque o dado e dinheiro: "a mais nova ganha" pode descartar um
lancamento digitado offline, e sem o historico nao haveria como saber nem como
recuperar.

## Por que JSONB e nao 25 tabelas tipadas

O trabalho do servidor aqui e replicar linhas. Com tabelas tipadas, cada coluna
nova no app exigiria deploy da API. As views `v_<tabela>`, criadas a partir da
allowlist, devolvem a parte boa da tabela tipada: da para consultar e relatar
em SQL normal.

## O lado do app

O cliente vive em `lib/sync/`. Nada nele e chamado automaticamente: o app
**nasce com o sync desligado** e se comporta exatamente como antes -- banco
local, zero rede -- ate o build apontar para um servidor:

```
flutter run --dart-define=VOX_SYNC_API=http://10.0.2.2:8080
```

`10.0.2.2` e como o emulador Android alcanca o `localhost` da maquina. No iOS
Simulator e `localhost`; em aparelho fisico, o IP da maquina na rede local.

Com isso, uma tela precisa saber uma linha so:

```dart
final r = await Sync.agora();   // ResultadoSync, nunca estoura
```

Chamar quando o app volta do background e depois de gravar algo e suficiente
para financas pessoais; um timer periodico so gastaria bateria.

As pecas, de fora para dentro:

| Arquivo | Papel |
| --- | --- |
| `sync.dart` | Monta banco + identidade + transporte. Unico ponto de entrada. |
| `sync_motor.dart` | Sobe o pendente, baixa, aplica, cuida do cursor. |
| `tradutor_fk.dart` | Traduz as 47 FKs entre o `id` local e o `sync_id`. |
| `sync_api_cliente.dart` | HTTP, com um retry de token em 401. |
| `sync_registry.dart` | As 25 tabelas, as FKs, a ordem topologica. |
| `identidade_firebase.dart` | O unico arquivo que importa Firebase. |

### As tres coisas que podiam corromper dado em silencio

**FK traduzida errada.** O servidor nunca ve o `id` INTEGER local, porque
`lancamentos.id = 1` e um lancamento diferente em cada aparelho. Na subida cada
FK vira o `sync_id` do pai; na descida, o `id` local. Um erro aqui nao da erro:
aponta para outra linha que existe, e o app mostra a despesa no cartao errado
sem reclamar. Daí `Traducao` ser um tipo fechado -- quem traduz e obrigado a
decidir o que fazer quando o pai nao existe.

**Pingue-pongue.** Gravar uma linha vinda do servidor dispararia os gatilhos da
v63, que a marcariam como pendente, e ela subiria de volta ao servidor que
acabou de manda-la. Toda escrita do motor roda com a guarda `sync_aplicando`
ligada, dentro de transacao. Vale tambem para limpar a fila de saida: o gatilho
de UPDATE marca `sync_pendente = 1` em **qualquer** update.

**Cursor na frente do dado.** O cursor so avanca depois de a pagina estar
gravada. Se o app morrer no meio, a pagina volta inteira no sync seguinte --
aplicar duas vezes a mesma versao nao muda nada, perder uma linha mudaria.

### A fila de entrada

Quando uma linha filha chega e o pai nao existe aqui (alguem apagou a conta no
celular enquanto o outro aparelho lancava nela), a linha vai para
`sync_fila_entrada` em vez de entrar com a FK anulada. FK nula em dado
financeiro e lancamento sem conta: um valor que nao aparece em relatorio nenhum
e que ninguem percebe que esta faltando.

E uma tabela, nao uma lista em memoria, porque o cursor avanca mesmo com a fila
cheia -- a fila passa a ser a unica copia daquela linha.
`SyncMotor.pendenciasDaFila()` devolve o que esta esperando e o que falta, para
a UI poder explicar em vez de so mostrar um numero.

### Outra pessoa logando no mesmo aparelho

Se `sync_dono` no banco local nao bate com o `uid` logado, o sync **para** e
devolve `SyncDonoDiferente`. As linhas daqui pertencem a conta anterior; subir
elas sob o uid novo entregaria os dados de um usuario para o outro. Limpar o
banco no logout e a decisao que ainda falta tomar.

### Primeiro sync de uma instalacao nova

A migration semeia categorias padrao na criacao do banco, e elas sobem como
dados do usuario. Duas instalacoes novas da mesma conta sobem dois conjuntos de
categorias padrao, com `sync_id` diferentes e nomes iguais. Nao e bug do sync,
e consequencia de semear no cliente; resolver pede ou semear com `sync_id`
deterministico, ou semear no servidor.

### O contrato entre as duas linguagens

`test/sync/contrato_json_test.dart` e `VoxFinance.Api.Tests/ContratoJsonTests.cs`
compartilham os mesmos literais JSON de proposito. Um nome de campo divergente
nao daria erro em lado nenhum: o corpo chega, o campo nao casa, `dados` fica
vazio, e a linha e gravada sem valor. Teste de unidade de um lado so nunca
pegaria isso.

## Acoplamento conhecido

`Sync/TabelasPermitidas.cs` espelha `kSyncTables` de
`lib/sync/sync_registry.dart` no app. Sao duas linguagens, logo duas listas.
Ao mexer em uma, mexa na outra; `GET /sync/tabelas` existe para o app detectar
a divergencia em vez de sofrer recusa silenciosa a cada sync.
