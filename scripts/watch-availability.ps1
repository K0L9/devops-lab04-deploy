<#
  Monitor dostępności w trakcie wdrożenia: co ~0,2 s pyta /version środowiska Docker (:8084)
  i Kubernetes (:8085), zapisuje każdą zmianę wersji oraz błędy. Na koniec – podsumowanie.
  Użycie:  .\scripts\watch-availability.ps1 -Minutes 8 -Log reports\availability.log
#>
param([double]$Minutes = 8, [string]$Log = "availability.log")

$targets = @{ "docker" = "http://localhost:8084/version"; "k8s" = "http://localhost:8085/version" }
$stats = @{}
foreach ($k in $targets.Keys) { $stats[$k] = @{ ok = 0; err = 0; last = "" } }
"start $(Get-Date -Format s)" | Set-Content $Log

$end = (Get-Date).AddMinutes($Minutes)
while ((Get-Date) -lt $end) {
    foreach ($k in $targets.Keys) {
        $s = $stats[$k]
        try {
            $v = Invoke-RestMethod $targets[$k] -TimeoutSec 2
            $s.ok++
            $now = "$($v.version) ($($v.color), $($v.hostname))"
            if ($v.version -ne $s.last) {
                "$(Get-Date -Format HH:mm:ss.fff) [$k] wersja -> $now" | Add-Content $Log
                $s.last = $v.version
            }
        } catch {
            $s.err++
            "$(Get-Date -Format HH:mm:ss.fff) [$k] BŁĄD: $($_.Exception.Message)" | Add-Content $Log
        }
    }
    Start-Sleep -Milliseconds 200
}
foreach ($k in $targets.Keys) {
    "PODSUMOWANIE [$k]: udane=$($stats[$k].ok) błędy=$($stats[$k].err)" | Add-Content $Log
}
