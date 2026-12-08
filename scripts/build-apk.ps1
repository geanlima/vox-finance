<#
.SYNOPSIS
    Constroi o APK (ou o AAB) do Vox Finance com a URL da API embutida.

.DESCRIPTION
    O sync nasce desligado: sem `VOX_SYNC_API` o app roda so com o banco
    local, sem rede e sem aviso nenhum na tela. A web ja era publicada com a
    URL embutida (`scripts/docker-publish.ps1` e `api/deploy/publicar.ps1`),
    mas o APK nao -- e um app sem URL nunca baixa o que foi lancado no
    navegador. Este script fecha esse buraco.

    O release e assinado com a chave de debug (ver
    `android/app/build.gradle.kts`), o que serve para instalar no proprio
    celular, nao para a Play Store.

.EXAMPLE
    .\build-apk.ps1
    .\build-apk.ps1 -Instalar
    .\build-apk.ps1 -UrlApi http://192.168.0.20:8080   # API na maquina local
    .\build-apk.ps1 -Formato appbundle
#>
[CmdletBinding()]
param(
    # A raiz da API vista do celular. SEM barra no fim: o cliente monta as
    # URLs por concatenacao (`'$base/sync/tabelas'`), entao uma barra
    # sobrando viraria `//sync`.
    [string]$UrlApi = 'https://www.gldevelop.com.br/voxfinance-api',

    [ValidateSet('apk', 'appbundle')]
    [string]$Formato = 'apk',

    # `lib/main.dart` e o unico entrypoint: `lib/main_v1.dart` nao tem `main()`.
    [string]$Entrypoint = 'lib/main.dart',

    # Instala no aparelho conectado via adb depois de construir.
    [switch]$Instalar
)

$ErrorActionPreference = 'Stop'

$raiz = Split-Path -Parent $PSScriptRoot
Set-Location $raiz

function Write-Passo([string]$texto) {
    Write-Host ''
    Write-Host "==> $texto" -ForegroundColor Cyan
}

# ---------------------------------------------------------------------------
# A URL errada aqui custa um build inteiro mais a instalacao no celular para
# so entao o sync falhar calado. Conferir antes sai mais barato.
# ---------------------------------------------------------------------------
$UrlApi = $UrlApi.Trim().TrimEnd('/')

if ($UrlApi -notmatch '^https?://') {
    Write-Error "UrlApi precisa comecar com http:// ou https://. Recebi: '$UrlApi'"
}

Write-Passo "Conferindo a API em $UrlApi/saude"
try {
    $saude = Invoke-RestMethod -Uri "$UrlApi/saude" -TimeoutSec 20
    Write-Host "    estado: $($saude.estado) | projeto: $($saude.projeto)"
}
catch {
    Write-Warning "A API nao respondeu: $($_.Exception.Message)"
    Write-Warning 'O build continua -- a URL vai embutida e o app tenta de novo a cada rodada.'
}

# `http://` exige cleartext no Android 9+. Vale para a API na maquina local.
if ($UrlApi.StartsWith('http://')) {
    Write-Warning 'URL em http://: o Android bloqueia trafego em texto puro por padrao.'
    Write-Warning 'Para testar na rede local, use https ou libere cleartext no AndroidManifest.'
}

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
Write-Passo "Buildando $Formato ($Entrypoint, API em $UrlApi)"
& flutter build $Formato `
    --release `
    --target $Entrypoint `
    --dart-define=VOX_SYNC_API=$UrlApi
if ($LASTEXITCODE -ne 0) { throw "flutter build $Formato falhou" }

if ($Formato -eq 'appbundle') {
    $saida = Join-Path $raiz 'build\app\outputs\bundle\release\app-release.aab'
}
else {
    # `copyReleaseApkAsVoxFinance`, no build.gradle.kts, deixa o APK com este
    # nome depois do assembleRelease.
    $saida = Join-Path $raiz 'build\app\outputs\flutter-apk\voxfinance.apk'
    if (-not (Test-Path $saida)) {
        $saida = Join-Path $raiz 'build\app\outputs\flutter-apk\app-release.apk'
    }
}

if (-not (Test-Path $saida)) {
    Write-Error "Build terminou mas o arquivo nao esta em $saida"
}

$mb = [math]::Round((Get-Item $saida).Length / 1MB, 1)
Write-Passo "Pronto: $saida ($mb MB)"

# ---------------------------------------------------------------------------
# Instalacao
# ---------------------------------------------------------------------------
if ($Instalar) {
    if ($Formato -eq 'appbundle') {
        Write-Warning 'Nao da para instalar um .aab por adb. Use -Formato apk.'
    }
    else {
        Write-Passo 'Instalando no aparelho conectado'
        & adb install -r $saida
        # Assinaturas diferentes (esta maquina vs. a do APK ja instalado) caem
        # aqui, como INSTALL_FAILED_UPDATE_INCOMPATIBLE. Desinstalar resolve,
        # mas apaga o SQLite do aparelho -- inclusive o que ainda nao subiu.
        if ($LASTEXITCODE -ne 0) {
            throw 'adb install falhou. Se foi INSTALL_FAILED_UPDATE_INCOMPATIBLE, sincronize o celular ANTES de desinstalar: desinstalar apaga os dados locais.'
        }
    }
}

Write-Host ''
Write-Host 'No celular, o menu lateral deve mostrar "Sincronizar agora" com esta URL:' -ForegroundColor Green
Write-Host "  $UrlApi" -ForegroundColor Green
Write-Host 'Se nao mostrar, a URL nao entrou no build -- confira o comando acima.'
