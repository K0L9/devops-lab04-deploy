<#
  Ręczne przełączenie ruchu (np. rollback) między blue i green na środowisku testowym.
  Użycie:  .\scripts\switch-color.ps1 blue
#>
param([Parameter(Mandatory)] [ValidateSet("blue", "green")] [string]$Color)
$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true

$nginx = "lab04-test-nginx-1"
$health = docker inspect --format "{{.State.Health.Status}}" "lab04-test-app-$Color-1"
if ($health -ne "healthy") { throw "app-$Color nie jest zdrowy ($health) – nie przełączam" }

docker exec $nginx sh -c "echo 'set `$active_color `"$Color`";' > /etc/nginx/active/active.conf && nginx -t -q && nginx -s reload"
Start-Sleep -Seconds 1
Invoke-RestMethod "http://localhost:8084/version"
