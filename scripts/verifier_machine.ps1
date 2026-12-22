# RevisIA - vérification de la machine (Windows PowerShell)
# Lancer depuis la racine du projet :  .\scripts\verifier_machine.ps1
# Si PowerShell refuse : Set-ExecutionPolicy -Scope CurrentUser RemoteSigned

$manque = @()

function Tester($nom, $commande, $aide) {
    $exe = $commande.Split(" ")[0]
    if (Get-Command $exe -ErrorAction SilentlyContinue) {
        $sortie = (Invoke-Expression "$commande 2>&1" | Select-Object -First 1) -as [string]
        Write-Host ("[OK]      {0,-10} {1}" -f $nom, $sortie) -ForegroundColor Green
    } else {
        Write-Host ("[MANQUE]  {0,-10} -> {1}" -f $nom, $aide) -ForegroundColor Red
        $script:manque += $nom
    }
}

Write-Host "`n=== Outils ===" -ForegroundColor Cyan
Tester "Git"     "git --version"     "https://git-scm.com/download/win"
Tester "Docker"  "docker --version"  "https://www.docker.com/products/docker-desktop (activer WSL 2)"
Tester "Python"  "python --version"  "https://www.python.org/downloads/ (cocher 'Add to PATH')"
Tester "Flutter" "flutter --version" "https://docs.flutter.dev/get-started/install/windows/web"

$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
            "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
            "$env:LocalAppData\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ }
if ($chrome) { Write-Host "[OK]      Chrome" -ForegroundColor Green }
else { Write-Host "[MANQUE]  Chrome     -> https://www.google.com/chrome/" -ForegroundColor Red; $manque += "Chrome" }

# Python 3.11+
try {
    $v = (python -c "import sys;print(f'{sys.version_info[0]}.{sys.version_info[1]}')") 2>$null
    if ([version]$v -lt [version]"3.11") { Write-Host "[ATTENTION] Python $v : il faut 3.11 ou plus" -ForegroundColor Yellow }
} catch {}

Write-Host "`n=== Docker ===" -ForegroundColor Cyan
try {
    $memOctets = docker info --format "{{.MemTotal}}" 2>$null
    if ($memOctets) {
        $memGo = [math]::Round([double]$memOctets / 1GB, 1)
        if ($memGo -ge 4) { Write-Host "[OK]      Mémoire Docker : $memGo Go" -ForegroundColor Green }
        else { Write-Host "[ATTENTION] Mémoire Docker : $memGo Go (4 Go conseillés : Docker Desktop > Settings > Resources)" -ForegroundColor Yellow }
    } else { Write-Host "[ATTENTION] Docker Desktop n'est pas démarré" -ForegroundColor Yellow }
} catch { Write-Host "[ATTENTION] Docker Desktop n'est pas démarré" -ForegroundColor Yellow }

Write-Host "`n=== Ports ===" -ForegroundColor Cyan
foreach ($p in 1521, 8000, 5000) {
    $occupe = Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue
    if ($occupe) { Write-Host "[OCCUPÉ]  port $p (processus $($occupe[0].OwningProcess))" -ForegroundColor Yellow }
    else { Write-Host "[OK]      port $p libre" -ForegroundColor Green }
}

Write-Host ""
if ($manque.Count -eq 0) { Write-Host "Tout est prêt. Étape suivante : copier .env.example en .env puis 'docker compose up -d'." -ForegroundColor Green }
else { Write-Host ("À installer : " + ($manque -join ", ")) -ForegroundColor Red }
