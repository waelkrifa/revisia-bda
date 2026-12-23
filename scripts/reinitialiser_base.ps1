# Réinstalle tout le schéma REVISIA (database/99_installer_tout.sql) dans le
# conteneur. ATTENTION : toutes les données sont recréées (comptes de test).
$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
Set-Location $racine

# Lecture de DB_PASSWORD dans .env, sans l'afficher
$ligne = Get-Content .env | Where-Object { $_ -match '^DB_PASSWORD=' } | Select-Object -First 1
if (-not $ligne) { throw 'DB_PASSWORD manquant dans .env' }
$env:DB_PASSWORD = $ligne.Substring('DB_PASSWORD='.Length).Trim()

docker exec -u root revisia-oracle rm -rf /tmp/database
docker cp database revisia-oracle:/tmp/database
docker cp scripts/installer_dans_conteneur.sh revisia-oracle:/tmp/database/installer.sh
# -e DB_PASSWORD sans valeur : Docker reprend la variable de ce processus
docker exec -e DB_PASSWORD revisia-oracle bash /tmp/database/installer.sh
$code = $LASTEXITCODE
Remove-Item Env:DB_PASSWORD
if ($code -ne 0) { throw "Installation en échec (code $code)" }
Write-Host 'Base réinitialisée. Pense à réimporter tes documents.'
