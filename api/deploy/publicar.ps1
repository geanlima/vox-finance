<#
.SYNOPSIS
    Publica a API e/ou a web do Vox Finance no VPS.

.DESCRIPTION
    A imagem Docker e construida AQUI e enviada pronta. O VPS tem 1 GB de RAM
    e ja roda nginx mais o ScriptSalux; `dotnet publish` com a imagem do SDK
    pede perto de 1 GB sozinho e derrubaria o resto por OOM.

    O transporte usa `scp -C`, que comprime na rede. Por isso a imagem vai
    como .tar simples: comprimir o arquivo antes so faria o trabalho duas
    vezes.

.EXAMPLE
    .\publicar.ps1                 # api + web
    .\publicar.ps1 -Parte api      # so a API
    .\publicar.ps1 -Parte web      # so a web
#>
[CmdletBinding()]
param(
    [ValidateSet('tudo', 'api', 'web')]
    [string]$Parte = 'tudo',

    [string]$Servidor = 'root@179.188.193.186',
    [string]$Chave    = "$env:USERPROFILE\.ssh\id_ed25519_locaweb",

    # A raiz da API vista de fora. Vira `--dart-define=VOX_SYNC_API` no build
    # da web. SEM barra no fim: o cliente monta as URLs por concatenacao
    # (`'$base/sync/tabelas'`), entao uma barra sobrando viraria `//sync`.
    [string]$UrlApi = 'https://www.gldevelop.com.br/voxfinance-api',

    # `lib/main.dart` e o unico entrypoint do projeto. `lib/main_v1.dart` so
    # declara o widget `VoxFinanceApp`, sem `main()` -- apontar para ele falha
    # a compilacao. A V1 nao fica de fora: o gate da V2 em `main.dart` desvia
    # para `VoxFinanceApp` depois do login.
    [string]$Entrypoint = 'lib/main.dart'
)

$ErrorActionPreference = 'Stop'

$raizApi = Split-Path -Parent $PSScriptRoot          # ...\vox_finance\api
$raiz    = Split-Path -Parent $raizApi               # ...\vox_finance
$tmp     = Join-Path $env:TEMP 'vox-publicar'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

$ssh = @('-i', $Chave)

function Write-Passo([string]$texto) {
    Write-Host ''
    Write-Host "==> $texto" -ForegroundColor Cyan
}

# ---------------------------------------------------------------------------
# API
# ---------------------------------------------------------------------------
if ($Parte -in 'tudo', 'api') {

    Write-Passo 'Construindo a imagem da API'
    & docker build -t voxfinance-api:latest $raizApi
    if ($LASTEXITCODE -ne 0) { throw 'docker build falhou' }

    $tar = Join-Path $tmp 'voxfinance-api.tar'
    Write-Passo 'Exportando a imagem'
    & docker save voxfinance-api:latest -o $tar
    if ($LASTEXITCODE -ne 0) { throw 'docker save falhou' }
    $mb = [math]::Round((Get-Item $tar).Length / 1MB)
    Write-Host "    $mb MB (comprimidos na rede pelo scp -C)"

    Write-Passo 'Enviando a imagem'
    & scp @ssh -C $tar "${Servidor}:/opt/voxfinance/voxfinance-api.tar"
    if ($LASTEXITCODE -ne 0) { throw 'scp da imagem falhou' }

    Write-Passo 'Carregando e subindo no servidor'
    # `up -d` so recria o que mudou. O Postgres fica de pe, com o volume
    # intacto -- nenhum passo aqui toca em dado.
    & ssh @ssh $Servidor @'
set -e
cd /opt/voxfinance
docker load -i voxfinance-api.tar
rm -f voxfinance-api.tar
docker compose -f docker-compose.prod.yml up -d
docker image prune -f
'@
    if ($LASTEXITCODE -ne 0) { throw 'deploy da API falhou' }

    Write-Passo 'Conferindo a saude'
    & curl.exe -fsS --max-time 20 "$UrlApi/saude"
    Write-Host ''
}

# ---------------------------------------------------------------------------
# Web
# ---------------------------------------------------------------------------
if ($Parte -in 'tudo', 'web') {

    Write-Passo "Buildando a web ($Entrypoint, API em $UrlApi)"
    Push-Location $raiz
    try {
        & flutter build web `
            --release `
            --target $Entrypoint `
            --base-href /voxfinance/ `
            --dart-define=VOX_SYNC_API=$UrlApi
        if ($LASTEXITCODE -ne 0) { throw 'flutter build web falhou' }
    }
    finally { Pop-Location }

    # Um build web tem centenas de arquivos pequenos. Copiar um a um por scp
    # leva minutos de latencia; um tar vai numa transferencia so.
    $pacote = Join-Path $tmp 'voxfinance-web.tgz'
    Write-Passo 'Empacotando'
    & tar.exe -czf $pacote -C (Join-Path $raiz 'build') web
    if ($LASTEXITCODE -ne 0) { throw 'empacotamento falhou' }

    Write-Passo 'Enviando e instalando'
    & scp @ssh -C $pacote "${Servidor}:/tmp/voxfinance-web.tgz"
    if ($LASTEXITCODE -ne 0) { throw 'scp da web falhou' }

    # Publica num diretorio novo e so entao troca: se a transferencia ou a
    # extracao falhar no meio, o site que esta no ar continua inteiro, em vez
    # de ficar meio velho e meio novo.
    & ssh @ssh $Servidor @'
set -e
rm -rf /var/www/voxfinance.novo
mkdir -p /var/www/voxfinance.novo
tar -xzf /tmp/voxfinance-web.tgz -C /var/www/voxfinance.novo --strip-components=1
rm -f /tmp/voxfinance-web.tgz
rm -rf /var/www/voxfinance.anterior
if [ -d /var/www/voxfinance ]; then mv /var/www/voxfinance /var/www/voxfinance.anterior; fi
mv /var/www/voxfinance.novo /var/www/voxfinance
chown -R www-data:www-data /var/www/voxfinance 2>/dev/null || true
'@
    if ($LASTEXITCODE -ne 0) { throw 'instalacao da web falhou' }
}

Write-Host ''
Write-Host 'Pronto.' -ForegroundColor Green
Write-Host '  web:  http://www.gldevelop.com.br/voxfinance/'
Write-Host "  api:  $UrlApi/saude"
