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

## Structure

```
database/   scripts SQL numérotés (tables, packages, triggers, vues)
backend/    API FastAPI
frontend/   application Flutter Web
docs/       rapport, MCD, captures d'écran
scripts/    scripts de vérification et de lancement
```
