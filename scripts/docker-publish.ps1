param(
    [string]$Tag = "latest"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not $env:DOCKERHUB_USER) {
    if (Test-Path .env) {
        Get-Content .env | ForEach-Object {
            if ($_ -match '^\s*DOCKERHUB_USER\s*=\s*(.+)\s*$') {
                $env:DOCKERHUB_USER = $Matches[1].Trim().Trim('"').Trim("'")
            }
        }
    }
}

if (-not $env:DOCKERHUB_USER) {
    Write-Error "Defina DOCKERHUB_USER no arquivo .env (ex.: DOCKERHUB_USER=geansilvalima)"
}

$apiUrl = "https://www.gldevelop.com.br/voxfinance-api"

function Invoke-Docker {
    param([Parameter(Mandatory)][string[]]$Args)
    & docker @Args
    if ($LASTEXITCODE -ne 0) {
        throw "Comando falhou (exit $LASTEXITCODE): docker $($Args -join ' ')"
    }
}

Write-Host "Conta Docker Hub: $($env:DOCKERHUB_USER)"
Write-Host "Build da web apontando para $apiUrl"
& flutter build web --release --base-href /voxfinance/ --dart-define=VOX_SYNC_API=$apiUrl
if ($LASTEXITCODE -ne 0) { throw "flutter build web falhou" }

Write-Host "Imagens: $($env:DOCKERHUB_USER)/vox-finance:$Tag e vox-finance-api:$Tag"
Invoke-Docker build, -t, "$($env:DOCKERHUB_USER)/vox-finance-api:$Tag", "$root\api"
Invoke-Docker build, -t, "$($env:DOCKERHUB_USER)/vox-finance:$Tag", -f, "$root\deploy\web\Dockerfile", $root

Write-Host "Push para o Docker Hub..."
Invoke-Docker push, "$($env:DOCKERHUB_USER)/vox-finance-api:$Tag"
Invoke-Docker push, "$($env:DOCKERHUB_USER)/vox-finance:$Tag"

Write-Host "Publicado. Tag: $Tag"
Write-Host "No servidor, em /opt/vox-finance:"
Write-Host "  docker compose -f docker-compose.prod.yml pull"
Write-Host "  docker compose -f docker-compose.prod.yml up -d"
