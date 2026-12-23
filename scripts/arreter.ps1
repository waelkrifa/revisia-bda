# Arrête l'API lancée par demarrer.ps1 puis le conteneur Oracle (les données restent dans le volume).
$racine = Split-Path -Parent $PSScriptRoot
Set-Location $racine
$fichierPid = Join-Path $racine 'backend\.uvicorn.pid'
if (Test-Path $fichierPid) {
    $id = Get-Content $fichierPid
    # /T : arrête aussi le processus enfant créé par --reload
    taskkill /PID $id /T /F | Out-Null
    Remove-Item $fichierPid
    Write-Host 'API arrêtée'
}
# 60 s pour laisser Oracle fermer la base proprement (10 s par défaut)
docker compose stop -t 60
