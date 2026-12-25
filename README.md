# RevisIA – Assistant de révision intelligent

![Démonstration de RevisIA](docs/demo/revisia_demo.gif)

[Voir la vidéo complète (MP4)](docs/demo/revisia_demo.mp4)

Projet de la matière **Bases de données avancées** – Master Professionnel Génie Logiciel, ISIMM, année 2026-2027.
Auteur : Wael Krifa

RevisIA transforme un cours (PDF, Markdown ou texte) en fiches de révision, QCM et explications pas à pas. Chaque affirmation cite la page source sous la forme `[p. X]`. L'application planifie ensuite les révisions avec l'algorithme SM-2.

**Toute la logique métier est écrite en PL/SQL dans Oracle Database 23ai** :
- packages, triggers (dont un trigger composé), vues et vue matérialisée ;
- recherche vectorielle, job planifié, rôles.

Le backend Python n'écrit jamais directement dans une table : il appelle les procédures des packages et lit les vues.

**Rapport du projet :** [docs/rapport_revisia.pdf](docs/rapport_revisia.pdf)

---

## Essayer en 3 étapes

Il suffit de **[Docker Desktop](https://www.docker.com/products/docker-desktop/)** (4 Go de mémoire pour Docker, 15 Go de disque libre). Ni Python, ni Flutter, ni Oracle à installer.

**1. Installer et lancer Docker Desktop**, puis ouvrir un terminal dans le dossier du projet.

**2. Créer le fichier de configuration.** Il n'y a rien à remplir :

```bash
cp .env.example .env
```

**3. Démarrer :**

```bash
docker compose up -d
```

Ouvrir ensuite **http://localhost:8000/app**.

Le premier démarrage prend plusieurs minutes, surtout pour télécharger les images. La base est créée, le schéma installé et le cours d'exemple « Les triggers dans Oracle » indexé automatiquement. Si la page ne répond pas encore, `docker compose logs -f api` montre l'avancement : l'application est prête à la ligne `Application startup complete`.

### Comptes de test

Le mot de passe est **`Revisia2026`** pour les trois.

| E-mail | Rôle | Contenu |
| --- | --- | --- |
| `amine@revisia.tn` | ETUDIANT | À essayer en premier : 2 matières, cours d'exemple indexé, QCM passés, cartes à réviser |
| `sarra@revisia.tn` | ETUDIANT | 2 autres matières : un étudiant ne voit pas les données d'un autre |
| `admin@revisia.tn` | ADMIN | Modifie les paramètres et recalcule les statistiques |

### Activer la vraie IA (facultatif, gratuit)

Sans clé, l'application est en **mode démo** : un bandeau l'indique, et les fiches et QCM sont construits à partir des phrases du cours, sans modèle de langage. Pour utiliser une vraie IA :

1. créer une clé gratuite sur **https://console.groq.com/keys** ;
2. la coller dans le fichier `.env`, sans espace ni guillemets : `LLM_API_KEY=gsk_...` ;
3. relancer l'API : `docker compose restart api`, puis recharger la page.

### Arrêter ou recommencer

| Action | Commande |
| --- | --- |
| Arrêter, en gardant les données | `docker compose stop` |
| Redémarrer | `docker compose up -d` |
| Tout effacer et repartir de zéro | `docker compose down -v` |
| Port 8000 déjà pris | mettre `API_PORT=8080` dans `.env`, puis `docker compose up -d` |

---

## Sommaire

**Pour essayer :** [Essayer en 3 étapes](#essayer-en-3-étapes) · [Comptes de test](#comptes-de-test) · [Activer la vraie IA](#activer-la-vraie-ia-facultatif-gratuit) · [Captures d'écran](#captures-décran)

**Pour comprendre et développer :**

1. [Architecture](#architecture)
2. [Modèle de données](#modèle-de-données)
3. [Objets PL/SQL](#objets-plsql)
4. [Installation pour le développement](#installation-pour-le-développement)
5. [Lancer le projet en développement](#lancer-le-projet-en-développement)
6. [Démo Docker : fonctionnement](#démo-docker--fonctionnement)
7. [Fiche de révision et export PDF](#fiche-de-révision-et-export-pdf)
8. [Partager une démo](#partager-une-démo)
9. [Variables du fichier .env](#variables-du-fichier-env)
10. [Tests et performance](#tests-et-performance)
11. [Structure du dépôt](#structure-du-dépôt)

---

## Captures d'écran

| Tableau de bord | Matières et import |
| --- | --- |
| ![Tableau de bord](docs/captures/01_tableau_de_bord.png) | ![Matières](docs/captures/02_matieres.png) |
| **Fiche de révision structurée (sommaire fixe)** | **Export PDF de la fiche** |
| ![Fiche](docs/captures/10_fiche_moderne.png) | ![PDF](docs/captures/11_fiche_pdf.png) |
| **QCM : une question à la fois** | **Révision du jour (SM-2)** |
| ![QCM](docs/captures/04_qcm.png) | ![Révision](docs/captures/05_revision.png) |
| **Base de données : tables, objets PL/SQL, journal** | **Paramètres (stockés dans Oracle)** |
| ![Base de données](docs/captures/06_base_de_donnees.png) | ![Paramètres](docs/captures/07_parametres.png) |

Résultats des tests PL/SQL et démonstration de la table mutante :

| `lancer_tous_les_tests.sql` | ORA-04091 évitée par le trigger composé |
| --- | --- |
| ![Tests PL/SQL](docs/captures/08_tests_plsql.png) | ![Table mutante](docs/captures/09_demo_table_mutante.png) |

---

## Architecture

```mermaid
flowchart LR
    F["Flutter Web<br/>(port 5000)"] -- "HTTP + JWT" --> A["FastAPI<br/>(port 8000)"]
    A -- "embeddings locaux<br/>fastembed, 384 dim." --> E[("all-MiniLM-L6-v2<br/>ONNX")]
    A -- "API compatible OpenAI<br/>(ou générateur factice)" --> L["LLM<br/>Groq / Ollama"]
    A -- "python-oracledb<br/>compte REVISIA_APP" --> O[("Oracle 23ai Free<br/>schéma REVISIA")]
    subgraph O2 [Oracle : logique métier]
      P["7 packages PL/SQL"] --- T["7 triggers"]
      T --- V["14 vues + 1 vue matérialisée"]
      V --- X["index vectoriel IVF<br/>job DBMS_SCHEDULER"]
    end
    O --- O2
```

| Couche | Technologie | Rôle |
| --- | --- | --- |
| Base de données | Oracle Database 23ai Free (Docker), PL/SQL, type `VECTOR(384, FLOAT32)` | Toutes les règles métier, la recherche vectorielle, la sécurité |
| Backend | Python 3.11, FastAPI, python-oracledb (mode thin), bcrypt, PyJWT | Authentification, extraction du texte, appel des packages |
| IA | fastembed (ONNX, sans PyTorch), modèle all-MiniLM-L6-v2 ; LLM compatible OpenAI (Groq, `openai/gpt-oss-120b`, par défaut) | Embeddings des passages et des questions ; rédaction des fiches, QCM et explications (RAG) |
| Frontend | Flutter Web, Riverpod, go_router, dio, fl_chart | Les 7 écrans du prototype |

**Parcours d'un document :**
1. Le backend extrait le texte page par page et le découpe en passages d'environ 800 caractères, sans jamais déborder sur la page suivante.
2. Il calcule un vecteur par passage.
3. Il appelle `pkg_document.ajouter_chunks` (FORALL … SAVE EXCEPTIONS) puis `marquer_indexe`.
4. Pour une explication, la question est vectorisée. `pkg_recherche.rechercher_passages` renvoie les 5 passages les plus proches (distance cosinus), et le LLM répond à partir de ces seuls passages en citant leurs pages.

**Sans clé LLM :** si `LLM_API_KEY` est vide, un générateur factice construit fiches, QCM et explications à partir des passages. L'interface affiche alors « Mode démo : IA factice ».

---

## Modèle de données

Les 14 tables sont présentées ci-dessous. Le modèle complet est dans [docs/modele_donnees.md](docs/modele_donnees.md), avec les attributs, les cardinalités, le modèle logique et la justification 3FN.

```mermaid
erDiagram
    UTILISATEUR ||--o{ MATIERE : possède
    UTILISATEUR ||--o{ TENTATIVE : passe
    UTILISATEUR ||--o{ CARTE_REVISION : révise
    MATIERE ||--o{ DOCUMENT : regroupe
    DOCUMENT ||--o{ CHUNK : "est découpé en"
    DOCUMENT ||--o{ FICHE : produit
    DOCUMENT ||--o{ QCM : produit
    QCM ||--o{ QUESTION : contient
    CHUNK |o--o{ QUESTION : "source de"
    QUESTION ||--|{ CHOIX : propose
    QCM ||--o{ TENTATIVE : "passé lors de"
    TENTATIVE ||--o{ REPONSE : comporte
    CHOIX ||--o{ REPONSE : "choisi dans"
    QUESTION ||--o{ CARTE_REVISION : "révisée par"
    CARTE_REVISION ||--o{ HISTORIQUE_REVISION : trace
```

Deux tables sont hors du diagramme :
- `JOURNAL_AUDIT`, alimentée par les triggers ;
- `PARAMETRE`, qui stocke les réglages de l'écran Paramètres.

---

## Objets PL/SQL

Tous ces objets sont créés par `database/99_installer_tout.sql`.

### Packages

| Package | Rôle |
| --- | --- |
| `pkg_document` | Création des documents, ajout des passages en masse (`FORALL … SAVE EXCEPTIONS`, tableaux associatifs liés depuis Python), passage au statut INDEXE ou ERREUR, enregistrement des fiches. |
| `pkg_qcm` | Création des QCM et de leurs questions (une seule bonne réponse), démarrage d'une tentative, enregistrement des réponses, calcul du score final et création des cartes des questions ratées. |
| `pkg_revision` | Algorithme SM-2 (facilité, intervalle, répétitions), aperçu de l'intervalle par bouton, cartes du jour (`SYS_REFCURSOR`), création des cartes depuis les erreurs (curseur paramétré, `BULK COLLECT … LIMIT`, `MERGE`). |
| `pkg_recherche` | Recherche des passages les plus proches d'une question. Elle est exacte (`FETCH EXACT`) sous 10 000 vecteurs et approchée (`FETCH APPROX`, index IVF) au-delà. Le package fournit aussi les passages représentatifs d'un document pour les fiches. |
| `pkg_compte` | Inscription (rôle ETUDIANT imposé), recherche d'un compte par e-mail pour la connexion, création et suppression des matières. |
| `pkg_fiche` | Enregistrement des fiches structurées : le JSON est converti en type JSON natif, son titre lu avec `JSON_VALUE`, et une fiche hors schéma est refusée (ORA-20060). |
| `pkg_admin` | Résumé du schéma, nombre de lignes de chaque table, objets PL/SQL et leur statut, journal d'audit, modification des paramètres (réservée au rôle ADMIN, vérifié dans la base), recalcul de la vue matérialisée. |

### Fonctions

| Fonction | Rôle |
| --- | --- |
| `f_taux_reussite` | Taux de réussite moyen d'un étudiant, éventuellement restreint à une matière. |
| `f_serie_revision` | Nombre de jours consécutifs de révision (la « série » du tableau de bord). |

### Triggers

| Trigger | Rôle |
| --- | --- |
| `trg_reponse_correction` | Remplit `REPONSE.EST_JUSTE` à partir du choix, quelle que soit l'origine de l'insertion. |
| `trg_tentative_score` | **Trigger composé** : recalcule le score de la tentative après l'instruction. Un trigger de ligne lèverait ORA-04091 (table mutante). La démonstration est dans `tests/test_triggers.sql`. |
| `trg_doc_statut_qcm`, `trg_doc_statut_fiche` | Refusent de générer un QCM ou une fiche sur un document non indexé (ORA-20010). |
| `trg_audit_document`, `trg_audit_tentative` | Écrivent dans `JOURNAL_AUDIT`, avec l'e-mail de l'utilisateur de l'application (`CLIENT_IDENTIFIER`). |
| `trg_parametre_maj` | Met à jour la date de modification d'un paramètre et l'inscrit au journal. |

### Vues, vue matérialisée et job

| Objet | Rôle |
| --- | --- |
| `v_progression_matiere` | Progression par matière : documents, QCM, score moyen, cartes dues, statut calculé (NOUVELLE, EN_COURS, A_REVOIR, ARCHIVEE). |
| `v_tableau_bord`, `v_activite_7j` | Chiffres du tableau de bord et cartes revues sur les 7 derniers jours. |
| `v_documents`, `v_passages`, `v_fiches`, `v_qcm`, `v_qcm_questions`, `v_tentatives`, `v_cartes`, `v_parametres` | Vues de lecture du backend : il n'a aucun droit sur les tables. |
| `v_fiche_notions` | Notions des fiches structurées, une ligne par notion, extraites du JSON avec `JSON_TABLE` (utilisée par l'export PDF). |
| `v_qcm_choix` | Choix d'une question **sans** la bonne réponse : elle ne peut pas fuiter pendant un QCM. |
| `v_correction` | Correction d'une tentative, visible seulement quand la tentative est TERMINEE. |
| `mv_stats_globales` | Vue matérialisée des statistiques globales (`REFRESH COMPLETE ON DEMAND`). |
| `JOB_CARTES_DU_JOUR` | Job `DBMS_SCHEDULER` qui recalcule la vue matérialisée chaque nuit à 2 h (heure de Tunis). |

### Sécurité

| Objet | Rôle |
| --- | --- |
| `role_etudiant` | `EXECUTE` sur les packages et `SELECT` sur les vues, aucun droit sur les tables. |
| `role_admin` | `role_etudiant`, plus la lecture des tables. |
| `REVISIA_APP` | Compte de connexion du backend, qui n'a que `role_etudiant`. Son mot de passe est passé en argument au script et n'est écrit dans aucun fichier versionné. |

---

## Installation pour le développement

Pour simplement essayer l'application, voir [Essayer en 3 étapes](#essayer-en-3-étapes). Cette section sert à modifier le code.

### 1. Prérequis

- **Docker Desktop**, avec environ 10 Go libres pour l'image Oracle.
- **Python 3.11**, sans PyTorch : les embeddings passent par ONNX.
- **Flutter 3.x**, avec le support web.
- **Git**.

Le script `scripts/verifier_machine.ps1` (Windows) ou `scripts/verifier_machine.sh` contrôle tout cela.

### 2. Configuration

```bash
cp .env.example .env      # valeurs d'exemple utilisables telles quelles en local
```

### 3. Base Oracle

```bash
docker compose up -d oracle           # sans le conteneur api ; la première fois : 2 à 5 minutes
docker compose logs -f oracle         # attendre « DATABASE IS READY TO USE! »
```

Au premier démarrage, le conteneur exécute `database/00_creer_utilisateur.sql`, qui crée le schéma REVISIA. On installe ensuite tous les objets :

```bash
.\scripts\reinitialiser_base.ps1      # Windows
bash scripts/reinitialiser_base.sh    # Linux / macOS / Git Bash
```

Ce script exécute `database/99_installer_tout.sql`, qui enchaîne les scripts dans l'ordre. Chaque script affiche ses propres tests (`OK` / `ECHEC`).

| Ordre | Script | Contenu |
| --- | --- | --- |
| 1 | `01_tables.sql` | 13 tables, contraintes, index, index vectoriel |
| 2 | `02_donnees_test.sql` | Comptes, matières, documents et passages de démonstration |
| 3 | `03_pkg_document.sql` | `pkg_document` + tests |
| 4 | `04_pkg_qcm.sql` | `pkg_qcm` + tests |
| 5 | `05_pkg_revision.sql` | `pkg_revision`, `f_taux_reussite` + tests |
| 6 | `06_triggers.sql` | 6 triggers |
| 7 | `07_vues_recherche_securite.sql` | Vues, vue matérialisée, `pkg_recherche`, `pkg_compte`, job, rôles, compte `REVISIA_APP` |
| 8 | `09_parametres.sql` | Table `PARAMETRE`, son trigger, `pkg_admin` |
| 9 | `11_fiche_json.sql` | Colonne `FICHE.CONTENU_JSON` (type JSON validé par un schéma JSON), `v_fiche_notions` (`JSON_TABLE`), `pkg_fiche` + tests. Relançable sans perte de données sur une base existante. |

Deux scripts sont à part :
- `08_performance.sql` contient les mesures de performance ; il est long et nettoie lui-même ses données.
- `10_reconstruire_index_vectoriel.sql` est à lancer après de gros imports.

Connexion avec SQL Developer :
- hôte `localhost`, port `1521`, service `FREEPDB1` ;
- utilisateur `REVISIA`, mot de passe = `APP_USER_PASSWORD`.

### 4. Backend

```bash
py -3.11 -m venv backend\.venv        # Windows  (python3.11 -m venv backend/.venv ailleurs)
backend\.venv\Scripts\pip install -r backend\requirements.txt
backend\.venv\Scripts\python -m playwright install chromium   # export PDF des fiches
cd backend
.venv\Scripts\python -m uvicorn app.main:app --reload --port 8000
```

Au premier démarrage, le modèle d'embeddings (environ 90 Mo) est téléchargé dans `backend/models/`. Les adresses utiles :
- état de la connexion à Oracle : http://localhost:8000/health ;
- documentation interactive de l'API : http://localhost:8000/docs.

### 5. Frontend

```bash
cd frontend
flutter pub get
flutter run -d chrome --web-port 5000
```

---

## Lancer le projet en développement

Une fois l'installation faite, trois scripts suffisent au quotidien :

| Action | Windows (PowerShell) | Linux / macOS / Git Bash |
| --- | --- | --- |
| Démarrer Oracle, l'API (8000) et Flutter (5000) | `.\scripts\demarrer.ps1` | `bash scripts/demarrer.sh` |
| Arrêter l'API, Flutter et Oracle | `.\scripts\arreter.ps1` | `bash scripts/arreter.sh` |
| Réinstaller le schéma (`99_installer_tout.sql`) | `.\scripts\reinitialiser_base.ps1` | `bash scripts/reinitialiser_base.sh` |
| Partager une démo par un lien public ([détails](#partager-une-démo)) | `.\scripts\partager.ps1` | — |

`demarrer` enchaîne les étapes suivantes :
1. il attend que le healthcheck d'Oracle soit « healthy » ;
2. au premier lancement, il crée le venv Python 3.11 ;
3. il démarre uvicorn en arrière-plan (journal dans `backend/uvicorn.log`) ;
4. il lance `flutter run -d chrome --web-port 5000`.

`arreter.ps1` arrête tous les processus qui écoutent sur les ports 8000 et 5000, avec leurs processus enfants, puis vérifie que les ports sont libres. Le PID enregistré ne suffit pas : `uvicorn --reload` lance un processus enfant qui garde le port ouvert. Si un port reste occupé, le script affiche le processus fautif et renvoie le code 1. Les fonctions communes aux scripts PowerShell sont dans `scripts/commun.ps1`.

`reinitialiser_base` lit `DB_PASSWORD` dans `.env` et le transmet au conteneur par une variable d'environnement : le mot de passe n'est ni affiché ni écrit dans un fichier.

---

## Démo Docker : fonctionnement

`docker-compose.yml` définit deux services :
- `oracle` : Oracle 23ai Free, avec ses données dans un volume ;
- `api` ([backend/Dockerfile](backend/Dockerfile)) : FastAPI, l'interface Flutter précompilée (`backend/web`), le modèle d'embeddings, Chromium pour les PDF et SQL*Plus.

Au démarrage, `api` attend qu'Oracle soit « healthy », puis lance [backend/app/installation.py](backend/app/installation.py) :
- **base vide** : exécution de `99_installer_tout.sql` avec SQL*Plus, import du cours d'exemple par les mêmes packages que l'interface, puis reconstruction de l'index vectoriel ;
- **base déjà installée** : rien n'est modifié ;
- **installation interrompue** : elle est reprise à zéro.

Le `.env` est monté en lecture seule dans le conteneur : il n'est jamais copié dans l'image, et un simple `restart` suffit pour prendre en compte une nouvelle clé.

Après une modification du code :

```bash
.\scripts\construire_web.ps1          # si frontend/ a changé : recompile vers backend/web
docker compose up -d --build api
```

Les scripts de développement (`demarrer`, `partager`) ne lancent que le service `oracle`. Le conteneur `api` et l'API de développement utilisent le même port 8000 : arrêter l'un avant de lancer l'autre (`docker compose stop api`).

---

## Fiche de révision et export PDF

Le modèle renvoie la fiche en **JSON strict** (prompt `backend/app/prompts/fiche.txt`) : titre, résumé, objectifs, notions, sections, comparaison, exemple de code, pièges, « à retenir » et mini-quiz, chaque élément avec sa page source. La réponse est validée par Pydantic (`FicheStructuree`) avec une seconde tentative si elle est invalide, puis par le schéma JSON de la contrainte `ck_fiche_json` dans Oracle. Le générateur factice (mode démo) produit le même format.

Dans l'onglet Fiche, la fiche s'affiche en cartes : résumé mis en avant, objectifs à cocher, grille des notions, sections repliables, tableau comparatif, code coloré avec un bouton Copier, encadrés « Pièges » et « À retenir », cartes de quiz qui se retournent, et un sommaire fixe à droite sur grand écran. Un clic sur un badge « p. X » ouvre le passage source ; tous les passages sont dans l'onglet Sources. Les anciennes fiches Markdown restent lisibles, avec un bouton « Convertir au nouveau format ».

`GET /fiches/{id}/pdf` renvoie un PDF A4 (`Fiche_<titre>.pdf`) : template Jinja2 (`backend/app/pdf/fiche.html`) imprimé par Chromium avec Playwright, polices Inter, Plus Jakarta Sans et JetBrains Mono intégrées, page de garde, numéros de page. Le bouton « Télécharger en PDF » récupère le fichier avec le jeton JWT puis le télécharge dans le navigateur ; cela marche aussi avec le lien de partage.

---

## Partager une démo

Pour faire tester l'interface depuis un autre PC sans rien y installer, `scripts/partager.ps1` ouvre un lien public temporaire avec un tunnel Cloudflare (Quick Tunnel, sans compte) :

```powershell
.\scripts\arreter.ps1     # libère le port 8000 si l'API de développement tourne
.\scripts\partager.ps1    # Ctrl+C pour arrêter le partage
```

Le script :
1. vérifie qu'Oracle est « healthy » ;
2. compile l'interface avec `flutter build web --release --base-href /app/ --dart-define=API_URL=same-origin` ;
3. lance l'API sur le port 8000. FastAPI sert aussi l'interface compilée (`frontend/build/web`) sur `/app/`, et `/` redirige vers `/app/`. Les routes de l'API ne changent pas ;
4. installe `cloudflared` si besoin (`winget install -e --id Cloudflare.cloudflared`), puis lance `cloudflared tunnel --url http://localhost:8000` ;
5. affiche le lien `https://xxxx.trycloudflare.com/app/` et les [comptes de test](#comptes-de-test).

Si le port est déjà occupé (par exemple par l'API de développement), le script affiche les processus en cause et propose de les arrêter. Options :
- `-SansBuild` réutilise un build déjà fait ;
- `-Port 8002` choisit un autre port ;
- `-Forcer` libère le port sans poser la question.

**Pourquoi `same-origin` :** l'application est compilée sans adresse d'API en dur. Elle appelle l'API à l'adresse de la page (`Uri.base.origin`), donc le même build fonctionne en local et derrière le tunnel. Comme tout passe par une seule origine, il n'y a pas de CORS à configurer. Sans `--dart-define`, Flutter appelle `http://localhost:8000` (développement).

**Ce qui est exposé :** uniquement le port de l'API, c'est-à-dire l'interface, les routes REST et la documentation `/docs`. **Le port 1521 d'Oracle n'est jamais exposé** : dans `docker-compose.yml`, il n'écoute que sur `127.0.0.1`, et le backend s'y connecte en local.

Le lien change à chaque lancement et reste ouvert tant que le script tourne. Toute personne qui le connaît peut se connecter avec les comptes de test et consommer la clé LLM du `.env`. Arrête le partage après la démo.

---

## Variables du fichier .env

Le fichier `.env` est ignoré par Git. Le modèle est `.env.example`.

| Variable | Rôle |
| --- | --- |
| `ORACLE_PASSWORD` | Mot de passe SYS/SYSTEM du conteneur Oracle |
| `APP_USER`, `APP_USER_PASSWORD` | Schéma propriétaire des objets (`REVISIA`) et son mot de passe |
| `DB_HOST`, `DB_PORT`, `DB_SERVICE` | Connexion du backend (`localhost`, `1521`, `FREEPDB1`) ; `docker-compose.yml` remplace l'hôte et le port dans le conteneur `api` |
| `DB_USER`, `DB_PASSWORD` | Compte du backend (`REVISIA_APP`) ; ce mot de passe est appliqué par `07_vues_recherche_securite.sql` |
| `LLM_BASE_URL`, `LLM_API_KEY`, `LLM_MODEL` | API compatible OpenAI (Groq : `https://api.groq.com/openai/v1`, modèle `openai/gpt-oss-120b`). Clé vide = mode démo |
| `EMBEDDING_MODEL` | Modèle d'embeddings (`sentence-transformers/all-MiniLM-L6-v2`, 384 dimensions) |
| `JWT_SECRET` | Clé de signature des jetons de connexion (longue et aléatoire) |
| `API_PORT` | Port de la démo Docker (8000) |

---

## Tests et performance

Tests PL/SQL : 52 cas, tous OK.

```bash
# depuis le dossier database, connecté en REVISIA, avec DB_PASSWORD en argument
sqlplus REVISIA/<APP_USER_PASSWORD>@FREEPDB1 @tests/lancer_tous_les_tests.sql "<DB_PASSWORD>"
```

| Script | Contenu |
| --- | --- |
| `tests/test_plsql.sql` | Création d'un QCM, tentative complète (score 75 %), SM-2 avec les qualités 5, 5 puis 2, ORA-20010, trigger composé sur un INSERT multi-lignes, fiche JSON (schéma et `JSON_TABLE`) |
| `tests/test_triggers.sql` | Chaque trigger, et la démonstration ORA-04091 : trigger simple contre trigger composé |
| `tests/test_securite.sql` | Connecté en `REVISIA_APP` : vues accessibles, tables refusées (ORA-00942), bonne réponse invisible |

Tests API : 39 tests pytest (dont la route PDF et le schéma de la fiche). Ils tournent sur la vraie base, avec un LLM simulé.

```bash
cd backend
.venv\Scripts\python -m pytest -v
```

Les mesures de performance sont dans [docs/performance.md](docs/performance.md), sur 20 000 passages :

| Mesure | Résultat |
| --- | ---: |
| Recherche exacte | 15,3 ms |
| Recherche approchée par l'index IVF (rappel@10 de 100 %) | 2,6 ms |
| Recherche limitée à un document | 0,2 ms |
| Suppression en cascade d'une matière, avec index des clés étrangères | 18,5 ms |
| Suppression en cascade d'une matière, sans ces index | 74,7 ms |

---

## Structure du dépôt

```
database/   scripts SQL numérotés, tests PL/SQL (database/tests)
backend/    API FastAPI (app/routers, app/services, app/prompts), Dockerfile, interface précompilée (web), tests pytest
frontend/   application Flutter Web (lib/core, lib/models, lib/services, lib/screens, lib/widgets)
docs/       rapport, modèle de données, mesures, captures, vidéo de démo, résultats des tests, cours d'exemple
scripts/    vérification de la machine, lancement, arrêt, réinitialisation, build web, captures, vidéo
```
