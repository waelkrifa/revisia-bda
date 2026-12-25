# Fonctions communes aux scripts PowerShell (chargées par « . $PSScriptRoot\commun.ps1 »).

# Lance une commande externe (docker, flutter, winget) : sous PowerShell 5.1,
# avec $ErrorActionPreference = 'Stop', leur sortie d'erreur (messages de
# progression) est prise pour une erreur dès que la sortie est redirigée.
# On juge donc sur le code de retour.
function Invoke-Externe([string]$message, [scriptblock]$commande) {
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = -1   # reste à -1 si la commande n'a pas pu être lancée
    & $commande 2>&1 | ForEach-Object { Write-Host "  $_" }
    if ($LASTEXITCODE -ne 0) { throw "$message (code $LASTEXITCODE)" }
}

# Attend que le conteneur Oracle soit « healthy » (au plus 7 min 30)
function Wait-Oracle {
    $etat = ''
    for ($i = 0; $i -lt 90; $i++) {
        $etat = & { $ErrorActionPreference = 'Continue'; docker inspect -f '{{.State.Health.Status}}' revisia-oracle 2>$null }
        if ($etat -eq 'healthy') { break }
        Write-Host -NoNewline '.'
        Start-Sleep -Seconds 5
    }
    Write-Host " $etat"
    if ($etat -ne 'healthy') { throw "Oracle n'est pas prêt (docker compose logs oracle)" }
}

# Arrête la démo Docker (service api) si elle tourne : elle utilise aussi le port 8000
function Stop-ApiDocker {
    $ErrorActionPreference = 'Continue'
    if (docker ps -q --filter 'name=^revisia-api$' 2>$null) {
        Write-Host 'Arrêt du conteneur revisia-api (démo Docker)'
        docker stop revisia-api 2>&1 | Out-Null
    }
}

# --- Ports -------------------------------------------------------------
# Pourquoi ne pas se contenter du PID enregistré : uvicorn --reload lance un
# processus enfant qui hérite du socket d'écoute. Si le parent disparaît,
# Windows affiche encore son PID (mort) comme propriétaire du port, alors que
# c'est l'enfant qui le garde ouvert. On arrête donc chaque processus qui
# écoute sur le port avec toute sa descendance, y compris les enfants d'un
# PID déjà mort.

function Get-PidsPort([int]$Port) {
    @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty OwningProcess -Unique | Where-Object { $_ -gt 0 })
}

function Get-Descendants([int]$Racine, $Tous) {
    foreach ($enfant in ($Tous | Where-Object { $_.ParentProcessId -eq $Racine -and $_.ProcessId -ne $Racine })) {
        Get-Descendants $enfant.ProcessId $Tous
        $enfant.ProcessId
    }
}

# Description lisible des processus qui écoutent sur le port
function Get-OccupantsPort([int]$Port) {
    foreach ($id in (Get-PidsPort $Port)) {
        $p = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
        if ($p) { "PID $id : $($p.Name) $($p.CommandLine)" } else { "PID $id : processus terminé (socket gardé par un processus enfant)" }
    }
}

# Arrête tout ce qui écoute sur le port, attend qu'il soit libre.
# Renvoie $true si le port est libre à la fin.
function Stop-ProcessusPort([int]$Port, [int]$AttenteSecondes = 15) {
    for ($essai = 0; $essai -lt 3; $essai++) {
        $pids = Get-PidsPort $Port
        if ($pids.Count -eq 0) { return $true }
        $tous = Get-CimInstance Win32_Process
        foreach ($id in $pids) {
            # descendants d'abord (ils gardent le socket), puis le processus lui-même
            $cibles = @(Get-Descendants $id $tous) + $id
            foreach ($c in $cibles) {
                $p = Get-Process -Id $c -ErrorAction SilentlyContinue
                # port publié par un conteneur : le processus est Docker Desktop
                # lui-même, l'arrêter couperait aussi Oracle
                if ($p -and $p.ProcessName -match '^(com\.docker|wslrelay|vpnkit|dockerd)') {
                    Write-Host "  port $Port : utilisé par un conteneur Docker (voir docker ps), laissé en place" -ForegroundColor Yellow
                    return $false
                }
                if ($p) {
                    Write-Host "  port $Port : arrêt de $($p.ProcessName) (PID $c)"
                    Stop-Process -Id $c -Force -ErrorAction SilentlyContinue
                }
            }
        }
        for ($i = 0; $i -lt $AttenteSecondes -and (Get-PidsPort $Port).Count -gt 0; $i++) { Start-Sleep -Seconds 1 }
    }
    return ((Get-PidsPort $Port).Count -eq 0)
}
