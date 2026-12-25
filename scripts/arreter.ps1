# Arrête l'API (port 8000), Flutter Web (port 5000) puis le conteneur Oracle
# (les données restent dans le volume).
$racine = Split-Path -Parent $PSScriptRoot
Set-Location $racine
. (Join-Path $PSScriptRoot 'commun.ps1')

Stop-ApiDocker

# PID enregistré par demarrer.ps1 : arbre complet (/T), dont l'enfant de --reload
$fichierPid = Join-Path $racine 'backend\.uvicorn.pid'
if (Test-Path $fichierPid) {
    $id = Get-Content $fichierPid
    & { $ErrorActionPreference = 'Continue'; taskkill /PID $id /T /F 2>&1 | Out-Null }
    Remove-Item $fichierPid
}

# Puis tout ce qui écoute encore sur les ports de l'API et de Flutter
# (processus enfants orphelins, API lancée à la main...)
$ok = $true
foreach ($port in 8000, 5000) {
    if (Stop-ProcessusPort $port) {
        Write-Host "Port $port libre"
    } else {
        $ok = $false
        Write-Host "Port $port toujours occupé :" -ForegroundColor Red
        Get-OccupantsPort $port | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    }
}
if ($ok) { Write-Host 'API et Flutter arrêtés' }

# 60 s pour laisser Oracle fermer la base proprement (10 s par défaut)
& { $ErrorActionPreference = 'Continue'; docker compose stop -t 60 }
if (-not $ok) { exit 1 }
