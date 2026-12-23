# RevisIA – Modèle de données

Ce document décrit le modèle conceptuel (MCD), le modèle logique et la justification de la normalisation des 14 tables de RevisIA (13 créées par `01_tables.sql`, plus PARAMETRE créée par `09_parametres.sql`).

## 1. Modèle conceptuel (MCD)

```mermaid
erDiagram
    UTILISATEUR ||--o{ MATIERE        : "possède"
    UTILISATEUR ||--o{ TENTATIVE      : "passe"
    UTILISATEUR ||--o{ CARTE_REVISION : "révise"
    MATIERE     ||--o{ DOCUMENT       : "regroupe"
    DOCUMENT    ||--o{ CHUNK          : "est découpé en"
    DOCUMENT    ||--o{ FICHE          : "produit"
    DOCUMENT    ||--o{ QCM            : "produit"
    QCM         ||--o{ QUESTION       : "contient"
    CHUNK       |o--o{ QUESTION       : "est la source de"
    QUESTION    ||--|{ CHOIX          : "propose"
    QCM         ||--o{ TENTATIVE      : "est passé lors de"
    TENTATIVE   ||--o{ REPONSE        : "comporte"
    QUESTION    ||--o{ REPONSE        : "reçoit"
    CHOIX       ||--o{ REPONSE        : "est sélectionné dans"
    QUESTION    ||--o{ CARTE_REVISION : "est révisée par"
    CARTE_REVISION ||--o{ HISTORIQUE_REVISION : "garde la trace de"

    UTILISATEUR {
        NUMBER    ID PK
        VARCHAR2  NOM
        VARCHAR2  EMAIL UK
        VARCHAR2  MOT_DE_PASSE_HASH
        VARCHAR2  ROLE "ETUDIANT | ADMIN"
        TIMESTAMP DATE_CREATION
    }
    MATIERE {
        NUMBER   ID PK
        NUMBER   UTILISATEUR_ID FK
        VARCHAR2 NOM
        VARCHAR2 COULEUR "#RRGGBB"
    }
    DOCUMENT {
        NUMBER    ID PK
        NUMBER    MATIERE_ID FK
        VARCHAR2  TITRE
        VARCHAR2  TYPE_SOURCE "PDF | TXT | MD | NOTES"
        NUMBER    NB_PAGES
        VARCHAR2  STATUT "EN_ATTENTE | INDEXE | ERREUR"
        TIMESTAMP DATE_IMPORT
    }
    CHUNK {
        NUMBER ID PK
        NUMBER DOCUMENT_ID FK
        NUMBER NUM_PAGE
        NUMBER ORDRE
        CLOB   CONTENU
        VECTOR EMBEDDING "VECTOR(384, FLOAT32)"
    }
    FICHE {
        NUMBER    ID PK
        NUMBER    DOCUMENT_ID FK
        VARCHAR2  TITRE
        CLOB      CONTENU "Markdown"
        TIMESTAMP DATE_GENERATION
    }
    QCM {
        NUMBER   ID PK
        NUMBER   DOCUMENT_ID FK
        VARCHAR2 TITRE
        NUMBER   NB_QUESTIONS
        VARCHAR2 DIFFICULTE "FACILE | MOYEN | DIFFICILE"
    }
    QUESTION {
        NUMBER   ID PK
        NUMBER   QCM_ID FK
        VARCHAR2 ENONCE
        CLOB     EXPLICATION
        NUMBER   CHUNK_SOURCE_ID FK "optionnel"
    }
    CHOIX {
        NUMBER   ID PK
        NUMBER   QUESTION_ID FK
        VARCHAR2 LIBELLE
        NUMBER   EST_CORRECT "0 | 1"
    }
    TENTATIVE {
        NUMBER    ID PK
        NUMBER    QCM_ID FK
        NUMBER    UTILISATEUR_ID FK
        TIMESTAMP DATE_DEBUT
        NUMBER    SCORE "0 à 100"
        VARCHAR2  STATUT "EN_COURS | TERMINEE"
    }
    REPONSE {
        NUMBER ID PK
        NUMBER TENTATIVE_ID FK
        NUMBER QUESTION_ID FK
        NUMBER CHOIX_ID FK
        NUMBER EST_JUSTE "0 | 1"
    }
    CARTE_REVISION {
        NUMBER ID PK
        NUMBER UTILISATEUR_ID FK
        NUMBER QUESTION_ID FK
        NUMBER FACILITE ">= 1.3"
        NUMBER INTERVALLE_JOURS
        NUMBER REPETITIONS
        DATE   PROCHAINE_DATE
    }
    HISTORIQUE_REVISION {
        NUMBER    ID PK
        NUMBER    CARTE_ID FK
        TIMESTAMP DATE_REVISION
        NUMBER    QUALITE "0..5"
        NUMBER    INTERVALLE_JOURS
    }
    PARAMETRE {
        VARCHAR2  CLE PK
        VARCHAR2  VALEUR
        VARCHAR2  DESCRIPTION
        TIMESTAMP DATE_MAJ
    }
    JOURNAL_AUDIT {
        NUMBER    ID PK
        VARCHAR2  TABLE_NOM
        VARCHAR2  OPERATION "INSERT | UPDATE | DELETE"
        VARCHAR2  UTILISATEUR
        TIMESTAMP DATE_OP
        VARCHAR2  DETAILS
    }
```

### Lecture des cardinalités

| Association | Cardinalité | Règle de gestion |
| --- | --- | --- |
| UTILISATEUR – MATIERE | 1,1 – 0,n | Une matière appartient à un seul étudiant ; un étudiant a zéro ou plusieurs matières. |
| MATIERE – DOCUMENT | 1,1 – 0,n | Un document est rangé dans une seule matière. |
| DOCUMENT – CHUNK | 1,1 – 0,n | Un document est découpé en passages ; il n'en a aucun tant qu'il est EN_ATTENTE. |
| DOCUMENT – FICHE / QCM | 1,1 – 0,n | Fiches et QCM sont générés à partir d'un seul document, et seulement s'il est INDEXE. |
| QCM – QUESTION | 1,1 – 0,n | Une question appartient à un seul QCM. |
| CHUNK – QUESTION | 0,1 – 0,n | Une question peut citer le passage dont elle est tirée (citation de page). Le lien est facultatif. |
| QUESTION – CHOIX | 1,1 – 1,n | Une question propose plusieurs choix (4 en pratique), dont exactement un correct (vérifié par pkg_qcm). |
| UTILISATEUR / QCM – TENTATIVE | 1,1 – 0,n | Une tentative est le passage d'un QCM par un étudiant ; il peut le repasser plusieurs fois. |
| TENTATIVE – REPONSE | 1,1 – 0,n | Une réponse par question au maximum dans une tentative. |
| UTILISATEUR / QUESTION – CARTE_REVISION | 1,1 – 0,n | Une carte SM-2 par couple (étudiant, question). |
| CARTE_REVISION – HISTORIQUE_REVISION | 1,1 – 0,n | Une ligne par révision d'une carte (ajoutée pour les statistiques). |
| JOURNAL_AUDIT | aucune | Table de traçabilité volontairement sans clé étrangère (voir plus bas). |
| PARAMETRE | aucune | Réglages clé-valeur de l'application (script 09). |

## 2. Modèle logique (relationnel)

Notation : clé primaire <u>soulignée</u>, clé étrangère précédée de `#`.

- **UTILISATEUR** (<u>ID</u>, NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE, DATE_CREATION)
  - EMAIL unique ; ROLE ∈ {ETUDIANT, ADMIN}
- **MATIERE** (<u>ID</u>, #UTILISATEUR_ID, NOM, COULEUR)
  - unique (UTILISATEUR_ID, NOM)
- **DOCUMENT** (<u>ID</u>, #MATIERE_ID, TITRE, TYPE_SOURCE, NB_PAGES, STATUT, DATE_IMPORT)
  - STATUT ∈ {EN_ATTENTE, INDEXE, ERREUR}
- **CHUNK** (<u>ID</u>, #DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU, EMBEDDING)
  - unique (DOCUMENT_ID, ORDRE) ; EMBEDDING de type VECTOR(384, FLOAT32)
- **FICHE** (<u>ID</u>, #DOCUMENT_ID, TITRE, CONTENU, DATE_GENERATION)
- **QCM** (<u>ID</u>, #DOCUMENT_ID, TITRE, NB_QUESTIONS, DIFFICULTE)
- **QUESTION** (<u>ID</u>, #QCM_ID, ENONCE, EXPLICATION, #CHUNK_SOURCE_ID)
  - CHUNK_SOURCE_ID → CHUNK(ID), facultatif
- **CHOIX** (<u>ID</u>, #QUESTION_ID, LIBELLE, EST_CORRECT)
  - EST_CORRECT ∈ {0, 1} ; unique (QUESTION_ID, ID), qui sert de cible à la clé composée de REPONSE
- **TENTATIVE** (<u>ID</u>, #QCM_ID, #UTILISATEUR_ID, DATE_DEBUT, SCORE, STATUT)
  - SCORE entre 0 et 100 ; STATUT ∈ {EN_COURS, TERMINEE}
- **REPONSE** (<u>ID</u>, #TENTATIVE_ID, #QUESTION_ID, #CHOIX_ID, EST_JUSTE)
  - unique (TENTATIVE_ID, QUESTION_ID) ; (QUESTION_ID, CHOIX_ID) → CHOIX(QUESTION_ID, ID)
- **CARTE_REVISION** (<u>ID</u>, #UTILISATEUR_ID, #QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE)
  - unique (UTILISATEUR_ID, QUESTION_ID) ; FACILITE ≥ 1,3
- **JOURNAL_AUDIT** (<u>ID</u>, TABLE_NOM, OPERATION, UTILISATEUR, DATE_OP, DETAILS)
- **HISTORIQUE_REVISION** (<u>ID</u>, #CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS)
  - QUALITE entre 0 et 5 ; l'étudiant se retrouve par la carte (pas de copie de UTILISATEUR_ID)
- **PARAMETRE** (<u>CLE</u>, VALEUR, DESCRIPTION, DATE_MAJ)

### Choix de conception

- **Clés techniques IDENTITY** partout : les clés naturelles (email, titre) peuvent changer, et une clé numérique courte rend les jointures et les index plus efficaces.
- **Suppressions en cascade** le long de la composition DOCUMENT → CHUNK / FICHE / QCM → QUESTION → CHOIX : un passage ou une question n'a pas de sens sans son document. QUESTION.CHUNK_SOURCE_ID passe en `ON DELETE SET NULL`, pour qu'une question survive si son passage source est réindexé.
- **JOURNAL_AUDIT sans clé étrangère** : le journal doit garder la trace d'une suppression, y compris celle de la ligne auditée. Une clé étrangère l'en empêcherait.
- **HISTORIQUE_REVISION ajoutée** (13ᵉ table) : CARTE_REVISION ne garde que l'état SM-2 courant. Le graphique « cartes revues sur 7 jours » et la série de jours de révision ont besoin de l'historique, écrit par `pkg_revision.maj_carte_sm2`.
- **Le PDF n'est pas stocké** : seuls le texte découpé (CHUNK.CONTENU) et son vecteur sont en base, ce qui suffit pour la recherche sémantique et les citations de page.

## 3. Justification de la normalisation (3FN)

**1FN.** Tous les attributs sont atomiques. Les choix d'une question ne sont pas une liste dans QUESTION mais des lignes de CHOIX, et les passages d'un document sont des lignes de CHUNK. Le vecteur EMBEDDING est une valeur unique du type VECTOR d'Oracle, manipulée comme un tout : on ne l'interroge jamais composante par composante.

**2FN.** Toutes les clés primaires sont des identifiants simples (ID). Aucune dépendance partielle n'est donc possible.

**3FN.** Dans chaque table, les attributs non clés dépendent de la clé et d'elle seule. Par exemple, le nom de la matière n'est pas recopié dans DOCUMENT : on l'obtient par MATIERE_ID. De même, l'utilisateur d'un document se retrouve en remontant à MATIERE, au lieu d'être stocké deux fois.

**Écarts maîtrisés.** Quatre attributs sont calculables à partir d'autres lignes. Ils sont gardés pour des raisons fonctionnelles ou de performance, et leur cohérence est garantie par la base elle-même, pas par l'application :

| Attribut | Se déduit de | Pourquoi le garder | Qui le maintient |
| --- | --- | --- | --- |
| REPONSE.QUESTION_ID | CHOIX.QUESTION_ID (dépendance transitive ID → CHOIX_ID → QUESTION_ID) | permet la contrainte unique (TENTATIVE_ID, QUESTION_ID), c'est-à-dire une seule réponse par question | clé étrangère composée (QUESTION_ID, CHOIX_ID) → CHOIX(QUESTION_ID, ID) : l'incohérence est impossible |
| REPONSE.EST_JUSTE | CHOIX.EST_CORRECT | historise la correction au moment de la réponse et évite une jointure dans les statistiques | trigger trg_reponse_correction |
| TENTATIVE.SCORE | moyenne de REPONSE.EST_JUSTE | lu à chaque affichage du tableau de bord | trigger composé trg_tentative_score |
| QCM.NB_QUESTIONS | COUNT(QUESTION) | nombre attendu, affiché avant de commencer | pkg_qcm |

Le schéma est donc en 3FN, à l'exception de ces redondances contrôlées. Chacune est documentée et protégée par une contrainte, un trigger ou un package, ce qui illustre la règle du projet : la logique métier vit dans Oracle.
