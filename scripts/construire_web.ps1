# Compile l'interface Flutter et met à jour backend\web, la version précompilée
# embarquée dans l'image Docker (Flutter n'est donc pas nécessaire pour la démo).
#
#   .\scripts\construire_web.ps1      à relancer après chaque modification de frontend\
#
# backend\web est suivi par Git : à commiter avec le code Dart correspondant.
$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
Set-Location $racine
. (Join-Path $PSScriptRoot 'commun.ps1')

# --no-web-resources-cdn : le moteur de rendu (CanvasKit) est servi par l'API,
# sans dépendre d'un serveur externe. Dossier de sortie séparé : le build
# utilisé par partager.ps1 (frontend\build\web) n'est pas touché.
$source = Join-Path $racine 'frontend\build\web_docker'
Push-Location frontend
try {
    Invoke-Externe 'flutter build web a échoué' {
        flutter build web --release --base-href /app/ --dart-define=API_URL=same-origin --no-web-resources-cdn --no-wasm-dry-run -o $source
    }
} finally { Pop-Location }

$cible = Join-Path $racine 'backend\web'
if (Test-Path $cible) { Remove-Item -Recurse -Force $cible }
Copy-Item -Recurse $source $cible

# Fichiers inutiles à l'exécution : symboles de débogage et moteurs réservés
# aux builds WebAssembly (skwasm, wimp)
Get-ChildItem -Recurse -File $cible |
    Where-Object { $_.Name -match '\.symbols$|\.js\.map$|^skwasm|^wimp|^\.last_build_id$' } |
    Remove-Item -Force

$taille = (Get-ChildItem -Recurse -File $cible | Measure-Object Length -Sum).Sum / 1MB
Write-Host ('backend\web à jour ({0:N1} Mo)' -f $taille) -ForegroundColor Green
