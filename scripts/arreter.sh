#!/usr/bin/env bash
# Arrête l'API lancée par demarrer.sh puis le conteneur Oracle (les données restent dans le volume).
cd "$(dirname "$0")/.."
if [ -f backend/.uvicorn.pid ]; then
  pid=$(cat backend/.uvicorn.pid)
  if command -v taskkill >/dev/null; then taskkill //PID "$pid" //T //F >/dev/null 2>&1 || true
  else kill "$pid" 2>/dev/null || true; fi
  rm -f backend/.uvicorn.pid
  echo "API arrêtée"
fi
# 60 s pour laisser Oracle fermer la base proprement (10 s par défaut)
docker compose stop -t 60
