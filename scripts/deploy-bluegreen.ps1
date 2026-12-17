<#
  Blue-green deployment na środowisko testowe (Docker Compose, projekt lab04-test).

  Kroki:
    1. upewnij się, że działa infrastruktura (db + nginx),
    2. odczytaj aktywny kolor z nginx (blue/green), nowa wersja idzie do drugiego koloru,
    3. uruchom nową wersję w nieaktywnym kolorze,
    4. poczekaj na health-check (Docker HEALTHCHECK + /version przez sieć wewnętrzną),
    5a. OK    -> przełącz nginx na nowy kolor (reload bez przerwy w ruchu); stary kolor
                zostaje uruchomiony jako gotowy do natychmiastowego rollbacku,
    5b. BŁĄD  -> zatrzymaj nowy kolor, ruch dalej obsługuje stara wersja (automatyczny rollback).

  Użycie:  .\scripts\deploy-bluegreen.ps1 -Tag 1.0.7
  Wymaga:  zmiennej środowiskowej POSTGRES_PASSWORD (w pipeline: sekret TEST_DB_PASSWORD).
#>
param(
    [Parameter(Mandatory)] [string]$Tag,
    [int]$HealthTimeoutSec = 60
)
$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true   # błąd komendy natywnej (docker) = wyjątek

$compose = @("compose", "-p", "lab04-test", "-f", "$PSScriptRoot\..\deploy\docker-compose.test-env.yml")
$nginx   = "lab04-test-nginx-1"

function Get-ActiveColor {
    # aktywny kolor jest zapisany w wolumenie nginx: set $active_color "blue";
    $line = docker exec $nginx cat /etc/nginx/active/active.conf
    if ($line -match '"(blue|green)"') { return $Matches[1] }
    return "blue"
}

function Get-ColorTag([string]$color) {
    # wersja aktualnie uruchomiona w danym kolorze (z obrazu kontenera), "none" gdy brak
    $img = docker ps -a --filter "name=^lab04-test-app-$color-1$" --format "{{.Image}}"
    if ($img) { return ($img -split ":")[-1] } else { return "none" }
}

Write-Host "==> 1. Infrastruktura (db, nginx)"
# tagi obu kolorów muszą być znane compose – bierzemy z działających kontenerów
$env:BLUE_TAG  = Get-ColorTag "blue"
$env:GREEN_TAG = Get-ColorTag "green"
# tag obrazu nginx = skrót jego plików; compose zbuduje obraz tylko, gdy takiego tagu jeszcze nie ma
$nginxFiles = Get-ChildItem "$PSScriptRoot\..\deploy\nginx" -File | Sort-Object Name
$env:NGINX_TAG = (($nginxFiles | Get-FileHash -Algorithm SHA256).Hash -join "").Substring(0, 12).ToLower()
try { docker image inspect "lab04-nginx:$env:NGINX_TAG" *> $null }
catch { docker @compose build nginx }   # brak obrazu z tym tagiem -> zbuduj
docker @compose up -d --pull never db nginx

$active = Get-ActiveColor
$target = if ($active -eq "blue") { "green" } else { "blue" }
Write-Host "==> 2. Aktywny kolor: $active (wersja $(Get-ColorTag $active)); nowa wersja $Tag -> $target"

Write-Host "==> 3. Start lab04-app:$Tag jako app-$target"
Set-Item "env:$($target.ToUpper())_TAG" $Tag
docker @compose up -d --no-deps --force-recreate "app-$target"

Write-Host "==> 4. Health-check app-$target (maks. $HealthTimeoutSec s)"
$container = "lab04-test-app-$target-1"
$deadline = (Get-Date).AddSeconds($HealthTimeoutSec)
$status = ""
while ((Get-Date) -lt $deadline) {
    $status = docker inspect --format "{{if .State.Health}}{{.State.Health.Status}}{{else}}brak{{end}}" $container
    Write-Host "    stan: $status"
    if ($status -eq "healthy") { break }
    Start-Sleep -Seconds 3
}
# dodatkowo: czy nowy kolor odpowiada właściwą wersją (zapytanie z kontenera nginx)
$versionOk = $false
if ($status -eq "healthy") {
    $json = docker exec $nginx wget -qO- "http://app-${target}:5000/version" | ConvertFrom-Json
    $versionOk = ($json.version -eq $Tag)
    Write-Host "    /version -> $($json.version) (kolor $($json.color))"
}

if (-not $versionOk) {
    Write-Host "==> 5. BŁĄD: app-$target nie przeszedł health-checku – ROLLBACK (ruch zostaje na $active)" -ForegroundColor Red
    docker logs --tail 30 $container
    docker @compose stop "app-$target"
    exit 1
}

Write-Host "==> 5. Przełączenie nginx: $active -> $target"
docker exec $nginx sh -c "echo 'set `$active_color `"$target`";' > /etc/nginx/active/active.conf && nginx -t -q && nginx -s reload"

Start-Sleep -Seconds 1
$resp = Invoke-WebRequest -UseBasicParsing "http://localhost:8084/version"
$info = $resp.Content | ConvertFrom-Json
if ($info.version -ne $Tag) {
    Write-Host "Smoke test przez nginx nie przeszedł – powrót na $active" -ForegroundColor Red
    docker exec $nginx sh -c "echo 'set `$active_color `"$active`";' > /etc/nginx/active/active.conf && nginx -s reload"
    exit 1
}
Write-Host "==> OK: http://localhost:8084 obsługuje wersja $($info.version), kolor $($info.color)" -ForegroundColor Green
Write-Host "    Stary kolor ($active) działa dalej – rollback: .\scripts\switch-color.ps1 $active"

# wynik dla pipeline (GitHub Actions: kolejne kroki mogą użyć tych wartości)
if ($env:GITHUB_OUTPUT) {
    "active_color=$target"   | Out-File -Append -Encoding utf8 $env:GITHUB_OUTPUT
    "previous_color=$active" | Out-File -Append -Encoding utf8 $env:GITHUB_OUTPUT
}
