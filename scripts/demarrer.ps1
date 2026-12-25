# Démarre RevisIA : Oracle (Docker), API FastAPI (port 8000), Flutter Web (port 5000).
$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
Set-Location $racine
. (Join-Path $PSScriptRoot 'commun.ps1')

Write-Host '1/4 Oracle...'
Invoke-Externe 'docker compose up a échoué' { docker compose up -d oracle }
Wait-Oracle

Stop-ApiDocker
# sinon uvicorn ou Flutter échoue sans message visible (journal caché)
foreach ($port in 8000, 5000) {
    $occupants = @(Get-OccupantsPort $port)
    if ($occupants.Count -gt 0) {
        $occupants | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        throw "Le port $port est déjà utilisé : lance d'abord scripts\arreter.ps1"
    }
}

Write-Host '2/4 Environnement Python...'
$py = Join-Path $racine 'backend\.venv\Scripts\python.exe'
if (-not (Test-Path $py)) {
    Invoke-Externe 'création du venv impossible' { py -3.11 -m venv backend\.venv }
    Invoke-Externe 'pip install a échoué' { & $py -m pip install -q -r backend\requirements.txt }
}

Write-Host '3/4 API sur http://localhost:8000 (journal : backend\uvicorn.log)'
$api = Start-Process -FilePath $py -ArgumentList '-m', 'uvicorn', 'app.main:app', '--reload', '--port', '8000' `
    -WorkingDirectory (Join-Path $racine 'backend') -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $racine 'backend\uvicorn.log') `
    -RedirectStandardError (Join-Path $racine 'backend\uvicorn.err.log')
Set-Content -Path (Join-Path $racine 'backend\.uvicorn.pid') -Value $api.Id
for ($i = 0; $i -lt 60; $i++) {
    try { Invoke-RestMethod http://localhost:8000/health | Out-Null; break } catch { Start-Sleep -Seconds 2 }
}

Write-Host '4/4 Flutter Web sur http://localhost:5000 (q pour quitter, puis scripts\arreter.ps1)'
Set-Location (Join-Path $racine 'frontend')
flutter run -d chrome --web-port 5000
