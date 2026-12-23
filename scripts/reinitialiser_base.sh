#!/usr/bin/env bash
# Réinstalle tout le schéma REVISIA (database/99_installer_tout.sql) dans le
# conteneur. ATTENTION : toutes les données sont recréées (comptes de test).
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1   # Git Bash : ne pas convertir /tmp en chemin Windows

DB_PASSWORD=$(grep -E '^DB_PASSWORD=' .env | cut -d= -f2- | tr -d '\r')
export DB_PASSWORD
[ -n "$DB_PASSWORD" ] || { echo "DB_PASSWORD manquant dans .env"; exit 1; }

docker exec -u root revisia-oracle rm -rf /tmp/database
docker cp database revisia-oracle:/tmp/database
docker cp scripts/installer_dans_conteneur.sh revisia-oracle:/tmp/database/installer.sh
docker exec -e DB_PASSWORD revisia-oracle bash /tmp/database/installer.sh
echo "Base réinitialisée. Pense à réimporter tes documents (les embeddings sont recalculés à l'import)."
