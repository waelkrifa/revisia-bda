#!/usr/bin/env bash
# RevisIA - vérification de la machine (Linux / macOS)
# Lancer depuis la racine du projet :  bash scripts/verifier_machine.sh

vert='\033[0;32m'; rouge='\033[0;31m'; jaune='\033[0;33m'; bleu='\033[0;36m'; fin='\033[0m'
manque=()

tester() {  # nom commande aide
  if command -v "$2" >/dev/null 2>&1; then
    printf "${vert}[OK]${fin}      %-10s %s\n" "$1" "$($2 --version 2>&1 | head -n1)"
  else
    printf "${rouge}[MANQUE]${fin}  %-10s -> %s\n" "$1" "$3"; manque+=("$1")
  fi
}

echo -e "\n${bleu}=== Outils ===${fin}"
tester Git git "https://git-scm.com/downloads"
tester Docker docker "https://docs.docker.com/get-docker/"
tester Python python3 "https://www.python.org/downloads/"
tester Flutter flutter "https://docs.flutter.dev/get-started/install"

if command -v google-chrome >/dev/null 2>&1 || command -v chromium >/dev/null 2>&1 || [ -d "/Applications/Google Chrome.app" ]; then
  echo -e "${vert}[OK]${fin}      Chrome"
else
  echo -e "${rouge}[MANQUE]${fin}  Chrome     -> https://www.google.com/chrome/"; manque+=("Chrome")
fi

if command -v python3 >/dev/null 2>&1; then
  python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3,11) else 1)' \
    || echo -e "${jaune}[ATTENTION]${fin} Python 3.11 ou plus est nécessaire"
fi

echo -e "\n${bleu}=== Docker ===${fin}"
mem=$(docker info --format '{{.MemTotal}}' 2>/dev/null)
if [ -n "$mem" ]; then
  go=$(awk "BEGIN {printf \"%.1f\", $mem/1073741824}")
  if awk "BEGIN {exit !($mem >= 4*1073741824)}"; then echo -e "${vert}[OK]${fin}      Mémoire Docker : $go Go"
  else echo -e "${jaune}[ATTENTION]${fin} Mémoire Docker : $go Go (4 Go conseillés)"; fi
else
  echo -e "${jaune}[ATTENTION]${fin} Docker n'est pas démarré"
fi

echo -e "\n${bleu}=== Ports ===${fin}"
for p in 1521 8000 5000; do
  if (command -v lsof >/dev/null && lsof -iTCP:$p -sTCP:LISTEN >/dev/null 2>&1) || \
     (command -v ss >/dev/null && ss -ltn 2>/dev/null | grep -q ":$p "); then
    echo -e "${jaune}[OCCUPÉ]${fin}  port $p"
  else
    echo -e "${vert}[OK]${fin}      port $p libre"
  fi
done

echo
if [ ${#manque[@]} -eq 0 ]; then
  echo -e "${vert}Tout est prêt. Étape suivante : cp .env.example .env puis docker compose up -d${fin}"
else
  echo -e "${rouge}À installer : ${manque[*]}${fin}"
fi
