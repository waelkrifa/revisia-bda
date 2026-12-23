# RevisIA – Assistant de révision intelligent

Projet de la matière **Bases de données avancées** – Master Professionnel Génie Logiciel, ISIMM.
Auteur : Wael Krifa

RevisIA transforme un PDF ou des notes de cours en fiches de révision, QCM et explications pas à pas (avec la page source citée), puis planifie les révisions avec l'algorithme SM-2. Toute la logique métier est écrite en PL/SQL dans Oracle Database 23ai.

## Stack

| Couche | Technologie |
| --- | --- |
| Base de données | Oracle Database 23ai Free (Docker), PL/SQL, type VECTOR |
| Backend | Python 3.11, FastAPI, python-oracledb |
| IA | Embeddings locaux (all-MiniLM-L6-v2) + LLM compatible OpenAI (Groq / Ollama) |
| Frontend | Flutter Web |

## Démarrage rapide

```bash
# 1. Vérifier la machine
./scripts/verifier_machine.sh          # Linux / macOS
.\scripts\verifier_machine.ps1         # Windows PowerShell

# 2. Configurer
cp .env.example .env                   # puis remplir les mots de passe et la clé API

# 3. Lancer Oracle (la première fois : 2 à 5 minutes)
docker compose up -d
docker compose logs -f oracle          # attendre « DATABASE IS READY TO USE! »
```

Connexion à la base (SQL Developer ou VS Code) :
hôte `localhost`, port `1521`, service `FREEPDB1`, utilisateur `REVISIA`, mot de passe = `APP_USER_PASSWORD` du fichier `.env`.

## Lancer le projet

| Action | Windows (PowerShell) | Linux / macOS / Git Bash |
| --- | --- | --- |
| Démarrer Oracle, l'API (8000) et Flutter (5000) | `.\scripts\demarrer.ps1` | `bash scripts/demarrer.sh` |
| Arrêter l'API et Oracle | `.\scripts\arreter.ps1` | `bash scripts/arreter.sh` |
| Réinstaller le schéma (99_installer_tout.sql) | `.\scripts\reinitialiser_base.ps1` | `bash scripts/reinitialiser_base.sh` |

`demarrer` attend que le healthcheck d'Oracle soit « healthy », crée le venv Python 3.11 au premier lancement, démarre uvicorn en arrière-plan (journal `backend/uvicorn.log`) puis `flutter run -d chrome --web-port 5000`.
`reinitialiser_base` lit `DB_PASSWORD` dans `.env` et le transmet au conteneur par variable d'environnement : il n'est ni affiché ni écrit dans un fichier.

## Structure

```
database/   scripts SQL numérotés (tables, packages, triggers, vues)
backend/    API FastAPI
frontend/   application Flutter Web
docs/       rapport, MCD, captures d'écran
scripts/    scripts de vérification et de lancement
```
