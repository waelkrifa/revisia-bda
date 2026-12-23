# Démarre RevisIA : Oracle (Docker), API FastAPI (port 8000), Flutter Web (port 5000).
$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
Set-Location $racine

Write-Host '1/4 Oracle...'
docker compose up -d
$etat = ''
for ($i = 0; $i -lt 90; $i++) {
    $etat = (docker inspect -f '{{.State.Health.Status}}' revisia-oracle) 2>$null
    if ($etat -eq 'healthy') { break }
    Write-Host -NoNewline '.'
    Start-Sleep -Seconds 5
}
Write-Host " $etat"
if ($etat -ne 'healthy') { throw "Oracle n'est pas prêt (docker compose logs oracle)" }

Write-Host '2/4 Environnement Python...'
$py = Join-Path $racine 'backend\.venv\Scripts\python.exe'
if (-not (Test-Path $py)) {
    py -3.11 -m venv backend\.venv
    & $py -m pip install -q -r backend\requirements.txt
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
