#!/usr/bin/env bash
# Démarre RevisIA : Oracle (Docker), API FastAPI (port 8000), Flutter Web (port 5000).
set -euo pipefail
cd "$(dirname "$0")/.."
RACINE=$(pwd)

echo "1/4 Oracle..."
docker compose stop api >/dev/null 2>&1 || true
docker compose up -d oracle   # sans le conteneur api : uvicorn utilise le port 8000
printf "   attente du healthcheck"
for i in $(seq 1 90); do
  etat=$(docker inspect -f '{{.State.Health.Status}}' revisia-oracle 2>/dev/null || echo absent)
  [ "$etat" = "healthy" ] && break
  printf "."; sleep 5
done
echo " $etat"
[ "$etat" = "healthy" ] || { echo "Oracle n'est pas prêt (docker compose logs oracle)"; exit 1; }

echo "2/4 Environnement Python..."
if [ ! -d backend/.venv ]; then
  if command -v py >/dev/null; then py -3.11 -m venv backend/.venv; else python3.11 -m venv backend/.venv; fi
  NOUVEAU=1
fi
if [ -x backend/.venv/Scripts/python.exe ]; then PY=backend/.venv/Scripts/python.exe; else PY=backend/.venv/bin/python; fi
[ "${NOUVEAU:-0}" = 1 ] && "$PY" -m pip install -q -r backend/requirements.txt

echo "3/4 API sur http://localhost:8000 (journal : backend/uvicorn.log)"
( cd backend && "$RACINE/$PY" -m uvicorn app.main:app --reload --port 8000 > uvicorn.log 2>&1 & echo $! > .uvicorn.pid )
for i in $(seq 1 60); do
  curl -sf http://localhost:8000/health >/dev/null && break
  sleep 2
done

echo "4/4 Flutter Web sur http://localhost:5000 (Ctrl+C pour quitter, puis scripts/arreter.sh)"
cd frontend
flutter run -d chrome --web-port 5000
