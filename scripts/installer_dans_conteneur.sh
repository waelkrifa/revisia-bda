#!/bin/bash
# Exécuté DANS le conteneur revisia-oracle par reinitialiser_base.ps1 / .sh.
# APP_USER_PASSWORD vient de l'environnement du conteneur (docker-compose),
# DB_PASSWORD est transmis par « docker exec -e DB_PASSWORD » : aucun mot de
# passe n'est écrit dans un fichier ni affiché.
set -e
cd /tmp/database
if [ -z "$DB_PASSWORD" ]; then
  echo "DB_PASSWORD absent : lance ce script via reinitialiser_base" >&2
  exit 1
fi
echo EXIT | sqlplus -s -L "REVISIA/${APP_USER_PASSWORD}@FREEPDB1" @99_installer_tout.sql "$DB_PASSWORD"
