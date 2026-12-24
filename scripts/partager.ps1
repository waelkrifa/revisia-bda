# Partage une démo de RevisIA par un lien public temporaire (Cloudflare Quick Tunnel).
#
#   .\scripts\partager.ps1            (Ctrl+C pour arrêter le partage)
#
# 1. vérifie qu'Oracle est healthy
# 2. compile l'interface : flutter build web --release --base-href /app/ --dart-define=API_URL=same-origin
# 3. lance l'API sur le port 8000 : elle sert aussi l'interface sur /app/
# 4. installe cloudflared si besoin, puis ouvre le tunnel vers http://localhost:8000
#
# Seul le port de l'API passe par le tunnel. Oracle (1521) n'est jamais
# exposé : il n'écoute que sur 127.0.0.1 (docker-compose.yml) et le backend
# s'y connecte en local.
param(
    [int]$Port = 8000,
    [switch]$SansBuild   # réutilise frontend\build\web déjà compilé
)
$ErrorActionPreference = 'Stop'

# Lance une commande externe (docker, flutter, winget) : sous PowerShell 5.1,
# avec 'Stop', leur sortie d'erreur (messages de progression) serait prise
# pour une erreur. On juge donc sur le code de retour.
function Invoke-Externe([string]$message, [scriptblock]$commande) {
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = -1   # reste à -1 si la commande n'a pas pu être lancée
    & $commande 2>&1 | ForEach-Object { Write-Host "  $_" }
    if ($LASTEXITCODE -ne 0) { throw "$message (code $LASTEXITCODE)" }
}

$racine = Split-Path -Parent $PSScriptRoot
Set-Location $racine

Write-Host '1/4 Oracle...'
Invoke-Externe 'docker compose up a échoué' { docker compose up -d }
$etat = ''
for ($i = 0; $i -lt 90; $i++) {
    $etat = & { $ErrorActionPreference = 'Continue'; docker inspect -f '{{.State.Health.Status}}' revisia-oracle 2>$null }
    if ($etat -eq 'healthy') { break }
    Write-Host -NoNewline '.'
    Start-Sleep -Seconds 5
}
Write-Host " $etat"
if ($etat -ne 'healthy') { throw "Oracle n'est pas prêt (docker compose logs oracle)" }

$py = Join-Path $racine 'backend\.venv\Scripts\python.exe'
if (-not (Test-Path $py)) { throw "Environnement Python absent : lance d'abord scripts\demarrer.ps1" }
if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) {
    throw "Le port $Port est déjà utilisé (API de développement ?) : lance d'abord scripts\arreter.ps1"
}

if ($SansBuild -and (Test-Path 'frontend\build\web\index.html')) {
    Write-Host '2/4 Interface : build existant réutilisé'
} else {
    Write-Host '2/4 Compilation de l''interface (flutter build web)...'
    Push-Location frontend
    try {
        Invoke-Externe 'flutter build web a échoué' { flutter build web --release --base-href /app/ --dart-define=API_URL=same-origin }
    } finally { Pop-Location }
}

Write-Host "3/4 API et interface sur http://localhost:$Port/app/ (journal : backend\partage.log)"
$api = Start-Process -FilePath $py -ArgumentList '-m', 'uvicorn', 'app.main:app', '--host', '127.0.0.1', '--port', "$Port" `
    -WorkingDirectory (Join-Path $racine 'backend') -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $racine 'backend\partage.log') `
    -RedirectStandardError (Join-Path $racine 'backend\partage.err.log')
$cloudflared = $null
try {
    $pret = $false
    for ($i = 0; $i -lt 60; $i++) {
        try { Invoke-RestMethod "http://localhost:$Port/health" | Out-Null; $pret = $true; break } catch { Start-Sleep -Seconds 2 }
    }
    if (-not $pret) { throw "L'API ne répond pas (backend\partage.err.log)" }

    Write-Host '4/4 Tunnel Cloudflare...'
    $exe = (Get-Command cloudflared -ErrorAction SilentlyContinue).Source
    if (-not $exe) {
        Write-Host 'cloudflared absent : installation avec winget'
        # winget.exe explicitement : sur certains PC, « winget » désigne d'abord
        # un fichier sans extension de System32, que PowerShell ne sait pas lancer
        $winget = (Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
        if (-not $winget) { throw 'winget absent : installe cloudflared à la main (https://github.com/cloudflare/cloudflared/releases)' }
        Invoke-Externe 'winget install a échoué' { & $winget install -e --id Cloudflare.cloudflared --accept-source-agreements --accept-package-agreements }
        # le PATH de cette console n'est pas mis à jour par winget
        $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
        $exe = (Get-Command cloudflared -ErrorAction SilentlyContinue).Source
        if (-not $exe) {
            $exe = @("${env:ProgramFiles(x86)}\cloudflared\cloudflared.exe", "$env:ProgramFiles\cloudflared\cloudflared.exe",
                     "$env:LOCALAPPDATA\Microsoft\WinGet\Links\cloudflared.exe") |
                Where-Object { Test-Path $_ } | Select-Object -First 1
        }
        if (-not $exe) { throw 'cloudflared introuvable après installation : ouvre une nouvelle console et relance' }
    }
    $journal = Join-Path $racine 'backend\cloudflared.log'
    Remove-Item $journal, (Join-Path $racine 'backend\cloudflared.out.log') -ErrorAction SilentlyContinue
    $cloudflared = Start-Process -FilePath $exe -ArgumentList 'tunnel', '--no-autoupdate', '--url', "http://localhost:$Port" `
        -WindowStyle Hidden -PassThru -RedirectStandardError $journal -RedirectStandardOutput (Join-Path $racine 'backend\cloudflared.out.log')

    # cloudflared écrit l'adresse publique dans son journal
    $url = $null
    for ($i = 0; $i -lt 60 -and -not $url; $i++) {
        Start-Sleep -Seconds 1
        if ($cloudflared.HasExited) { throw "cloudflared s'est arrêté (backend\cloudflared.log)" }
        $m = Select-String -Path $journal -Pattern 'https://[a-z0-9-]+\.trycloudflare\.com' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($m) { $url = $m.Matches[0].Value }
    }
    if (-not $url) { throw "Adresse du tunnel introuvable (backend\cloudflared.log)" }

    Write-Host ''
    Write-Host '=================================================================' -ForegroundColor Green
    Write-Host "  Lien public : $url/app/" -ForegroundColor Green
    Write-Host '=================================================================' -ForegroundColor Green
    Write-Host '  Comptes de test (mot de passe : Revisia2026)'
    Write-Host '    amine@revisia.tn, sarra@revisia.tn (étudiants)'
    Write-Host '    admin@revisia.tn (administrateur)'
    Write-Host ''
    Write-Host '  Le lien change à chaque lancement. Toute personne qui le connaît'
    Write-Host '  peut utiliser la démo (et la clé LLM du .env) tant qu''il est ouvert.'
    Write-Host '  Ctrl+C pour arrêter le partage.' -ForegroundColor Yellow
    Write-Host ''
    while (-not $cloudflared.HasExited) { Start-Sleep -Seconds 1 }
    Write-Host "cloudflared s'est arrêté (backend\cloudflared.log)"
} finally {
    # exécuté aussi sur Ctrl+C
    Write-Host 'Arrêt du partage...'
    if ($cloudflared -and -not $cloudflared.HasExited) { Stop-Process -Id $cloudflared.Id -Force -ErrorAction SilentlyContinue }
    if ($api -and -not $api.HasExited) { & { $ErrorActionPreference = 'Continue'; taskkill /PID $api.Id /T /F 2>&1 | Out-Null } }
    Write-Host 'Partage arrêté (Oracle reste démarré : scripts\arreter.ps1 pour l''arrêter).'
}
