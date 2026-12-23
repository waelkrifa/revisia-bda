-- =====================================================================
-- RevisIA - 07_vues_recherche_securite.sql
-- Vues de lecture pour le backend, vue matérialisée du tableau de bord,
-- package de recherche vectorielle pkg_recherche, package pkg_compte
-- (inscription, matières), job DBMS_SCHEDULER, rôles et utilisateur
-- applicatif REVISIA_APP.
-- À exécuter en REVISIA sur FREEPDB1, après 06. Relançable.
--
-- Paramètre : le mot de passe de REVISIA_APP (DB_PASSWORD du .env),
-- passé en argument et jamais écrit dans un fichier versionné :
--   sqlplus REVISIA/...@FREEPDB1 @07_vues_recherche_securite.sql "<DB_PASSWORD>"
-- Les scripts scripts/reinitialiser_base.* le lisent dans le .env au
-- moment de l'exécution et le transmettent par une variable
-- d'environnement du conteneur.
--
-- Codes d'erreur métier de ce script :
--   -20040  adresse e-mail déjà utilisée
--   -20041  paramètre invalide (nom, e-mail, couleur, mode de recherche)
--   -20042  utilisateur inexistant
--   -20043  matière inexistante ou appartenant à un autre utilisateur
--   -20044  mot de passe de REVISIA_APP absent ou trop court
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200
SET VERIFY OFF
-- le mot de passe est lu dans le premier argument du script
SET DEFINE ON
DEFINE mdp_app = '&1'
SET DEFINE OFF

-- =====================================================================
-- 1. Fonction f_serie_revision : nombre de jours consécutifs avec au
--    moins une révision, en partant d'aujourd'hui. Si l'étudiant n'a pas
--    encore révisé aujourd'hui, la série part d'hier : elle n'est pas
--    « cassée » avant la fin de la journée.
-- =====================================================================
CREATE OR REPLACE FUNCTION f_serie_revision (
    p_utilisateur_id IN UTILISATEUR.ID%TYPE) RETURN PLS_INTEGER
IS
    -- jours distincts de révision, du plus récent au plus ancien
    CURSOR c_jours IS
        SELECT DISTINCT TRUNC(CAST(h.DATE_REVISION AS DATE)) AS JOUR
          FROM HISTORIQUE_REVISION h
          JOIN CARTE_REVISION c ON c.ID = h.CARTE_ID
         WHERE c.UTILISATEUR_ID = p_utilisateur_id
         ORDER BY JOUR DESC;
    v_attendu  DATE := TRUNC(SYSDATE);
    v_serie    PLS_INTEGER := 0;
BEGIN
    FOR r IN c_jours LOOP
        IF v_serie = 0 AND r.JOUR = TRUNC(SYSDATE) - 1 THEN
            v_attendu := r.JOUR;          -- pas encore révisé aujourd'hui
        END IF;
        EXIT WHEN r.JOUR <> v_attendu;    -- trou dans la série
        v_serie   := v_serie + 1;
        v_attendu := v_attendu - 1;
    END LOOP;
    RETURN v_serie;
END f_serie_revision;
/

-- =====================================================================
-- 2. Vues de lecture
--    Le backend ne lit que des vues. Chacune expose UTILISATEUR_ID pour
--    que le backend filtre sur l'étudiant connecté (WHERE UTILISATEUR_ID
--    = :id). Les vues masquent aussi ce qui ne doit pas sortir de la base :
--    pas de hachage de mot de passe, pas de bonne réponse avant la fin
--    d'une tentative, pas de vecteur.
-- =====================================================================

-- Progression par utilisateur et par matière --------------------------
-- Les agrégats sont calculés dans des vues en ligne (une par table) puis
-- joints : joindre directement DOCUMENT, QCM et TENTATIVE multiplierait
-- les lignes et fausserait COUNT et AVG.
-- STATUT est déduit des données (pas de colonne à tenir à jour) :
--   NOUVELLE  aucune tentative terminée
--   A_REVOIR  score moyen < 60 % ou au moins 3 cartes dues
--   ARCHIVEE  aucune activité depuis 60 jours
--   EN_COURS  sinon
CREATE OR REPLACE VIEW v_progression_matiere AS
WITH
docs AS (
    SELECT MATIERE_ID,
           COUNT(*)                                       AS NB_DOCUMENTS,
           COUNT(CASE WHEN STATUT = 'INDEXE' THEN 1 END)  AS NB_DOCUMENTS_INDEXES,
           MAX(DATE_IMPORT)                               AS DERNIER_IMPORT
      FROM DOCUMENT
     GROUP BY MATIERE_ID
),
qcms AS (
    SELECT d.MATIERE_ID, COUNT(*) AS NB_QCM
      FROM QCM q
      JOIN DOCUMENT d ON d.ID = q.DOCUMENT_ID
     GROUP BY d.MATIERE_ID
),
tent AS (
    SELECT d.MATIERE_ID, t.UTILISATEUR_ID,
           COUNT(*)              AS NB_TENTATIVES,
           ROUND(AVG(t.SCORE), 2) AS SCORE_MOYEN,
           MAX(t.DATE_DEBUT)     AS DERNIER_PASSAGE
      FROM TENTATIVE t
      JOIN QCM q      ON q.ID = t.QCM_ID
      JOIN DOCUMENT d ON d.ID = q.DOCUMENT_ID
     WHERE t.STATUT = 'TERMINEE'
     GROUP BY d.MATIERE_ID, t.UTILISATEUR_ID
),
cartes AS (
    SELECT d.MATIERE_ID, c.UTILISATEUR_ID, COUNT(*) AS CARTES_DUES
      FROM CARTE_REVISION c
      JOIN QUESTION qu ON qu.ID = c.QUESTION_ID
      JOIN QCM q       ON q.ID = qu.QCM_ID
      JOIN DOCUMENT d  ON d.ID = q.DOCUMENT_ID
     WHERE c.PROCHAINE_DATE <= TRUNC(SYSDATE)
     GROUP BY d.MATIERE_ID, c.UTILISATEUR_ID
)
SELECT m.UTILISATEUR_ID,
       m.ID                           AS MATIERE_ID,
       m.NOM                          AS MATIERE,
       m.COULEUR,
       NVL(docs.NB_DOCUMENTS, 0)         AS NB_DOCUMENTS,
       NVL(docs.NB_DOCUMENTS_INDEXES, 0) AS NB_DOCUMENTS_INDEXES,
       NVL(qcms.NB_QCM, 0)               AS NB_QCM,
       NVL(tent.NB_TENTATIVES, 0)        AS NB_TENTATIVES,
       tent.SCORE_MOYEN,
       NVL(cartes.CARTES_DUES, 0)        AS CARTES_DUES,
       tent.DERNIER_PASSAGE,
       GREATEST(NVL(tent.DERNIER_PASSAGE, docs.DERNIER_IMPORT),
                NVL(docs.DERNIER_IMPORT, tent.DERNIER_PASSAGE)) AS DERNIERE_ACTIVITE,
       CASE
           WHEN GREATEST(NVL(tent.DERNIER_PASSAGE, docs.DERNIER_IMPORT),
                         NVL(docs.DERNIER_IMPORT, tent.DERNIER_PASSAGE))
                < SYSTIMESTAMP - INTERVAL '60' DAY                    THEN 'ARCHIVEE'
           WHEN tent.NB_TENTATIVES IS NULL                            THEN 'NOUVELLE'
           WHEN tent.SCORE_MOYEN < 60 OR NVL(cartes.CARTES_DUES, 0) >= 3 THEN 'A_REVOIR'
           ELSE 'EN_COURS'
       END                            AS STATUT
  FROM MATIERE m
  LEFT JOIN docs   ON docs.MATIERE_ID = m.ID
  LEFT JOIN qcms   ON qcms.MATIERE_ID = m.ID
  LEFT JOIN tent   ON tent.MATIERE_ID = m.ID   AND tent.UTILISATEUR_ID = m.UTILISATEUR_ID
  LEFT JOIN cartes ON cartes.MATIERE_ID = m.ID AND cartes.UTILISATEUR_ID = m.UTILISATEUR_ID;

COMMENT ON TABLE v_progression_matiere IS 'Score moyen, tentatives, cartes dues et dernier passage par utilisateur et matière';

-- Chiffres du tableau de bord d'un étudiant (calculés en direct) ------
CREATE OR REPLACE VIEW v_tableau_bord AS
SELECT u.ID   AS UTILISATEUR_ID,
       u.NOM,
       (SELECT COUNT(*)
          FROM DOCUMENT d JOIN MATIERE m ON m.ID = d.MATIERE_ID
         WHERE m.UTILISATEUR_ID = u.ID AND d.STATUT = 'INDEXE')      AS NB_DOCUMENTS_INDEXES,
       (SELECT COUNT(*) FROM TENTATIVE t
         WHERE t.UTILISATEUR_ID = u.ID AND t.STATUT = 'TERMINEE')    AS NB_QCM_PASSES,
       f_taux_reussite(u.ID)                                          AS TAUX_REUSSITE,
       f_serie_revision(u.ID)                                         AS SERIE_JOURS,
       (SELECT COUNT(*) FROM CARTE_REVISION c
         WHERE c.UTILISATEUR_ID = u.ID
           AND c.PROCHAINE_DATE <= TRUNC(SYSDATE))                    AS CARTES_DUES,
       (SELECT COUNT(*) FROM CARTE_REVISION c
         WHERE c.UTILISATEUR_ID = u.ID)                               AS NB_CARTES
  FROM UTILISATEUR u;

COMMENT ON TABLE v_tableau_bord IS 'Les 4 indicateurs du tableau de bord et le badge « cartes dues » de chaque utilisateur';

-- Cartes revues sur les 7 derniers jours (une ligne par jour, y compris
-- les jours sans révision, pour que le graphique ait toujours 7 barres)
CREATE OR REPLACE VIEW v_activite_7j AS
WITH jours AS (
    SELECT TRUNC(SYSDATE) - (LEVEL - 1) AS JOUR
      FROM DUAL
   CONNECT BY LEVEL <= 7
)
SELECT u.ID AS UTILISATEUR_ID,
       j.JOUR,
       (SELECT COUNT(*)
          FROM HISTORIQUE_REVISION h
          JOIN CARTE_REVISION c ON c.ID = h.CARTE_ID
         WHERE c.UTILISATEUR_ID = u.ID
           AND h.DATE_REVISION >= j.JOUR
           AND h.DATE_REVISION <  j.JOUR + 1) AS NB_CARTES
  FROM UTILISATEUR u
 CROSS JOIN jours j;

COMMENT ON TABLE v_activite_7j IS 'Nombre de cartes revues par jour sur les 7 derniers jours';

-- Documents ------------------------------------------------------------
CREATE OR REPLACE VIEW v_documents AS
SELECT d.ID              AS DOCUMENT_ID,
       d.MATIERE_ID,
       m.UTILISATEUR_ID,
       m.NOM             AS MATIERE,
       m.COULEUR,
       d.TITRE,
       d.TYPE_SOURCE,
       d.NB_PAGES,
       d.STATUT,
       d.DATE_IMPORT,
       (SELECT COUNT(*) FROM CHUNK c WHERE c.DOCUMENT_ID = d.ID) AS NB_PASSAGES,
       (SELECT COUNT(*) FROM CHUNK c WHERE c.DOCUMENT_ID = d.ID
           AND c.EMBEDDING IS NOT NULL)                         AS NB_PASSAGES_VECTORISES,
       (SELECT COUNT(*) FROM FICHE f WHERE f.DOCUMENT_ID = d.ID) AS NB_FICHES,
       (SELECT COUNT(*) FROM QCM q WHERE q.DOCUMENT_ID = d.ID)   AS NB_QCM
  FROM DOCUMENT d
  JOIN MATIERE m ON m.ID = d.MATIERE_ID;

-- Passages d'un document (sans le vecteur, inutile hors de la base) -----
CREATE OR REPLACE VIEW v_passages AS
SELECT c.ID AS CHUNK_ID, c.DOCUMENT_ID, m.UTILISATEUR_ID,
       c.NUM_PAGE, c.ORDRE, c.CONTENU,
       CASE WHEN c.EMBEDDING IS NULL THEN 0 ELSE 1 END AS A_EMBEDDING
  FROM CHUNK c
  JOIN DOCUMENT d ON d.ID = c.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID;

-- Fiches ---------------------------------------------------------------
CREATE OR REPLACE VIEW v_fiches AS
SELECT f.ID AS FICHE_ID, f.DOCUMENT_ID, m.UTILISATEUR_ID,
       d.TITRE AS DOCUMENT, f.TITRE, f.CONTENU, f.DATE_GENERATION
  FROM FICHE f
  JOIN DOCUMENT d ON d.ID = f.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID;

-- QCM ------------------------------------------------------------------
CREATE OR REPLACE VIEW v_qcm AS
SELECT q.ID AS QCM_ID, q.DOCUMENT_ID, m.UTILISATEUR_ID,
       d.TITRE AS DOCUMENT, m.NOM AS MATIERE,
       q.TITRE, q.NB_QUESTIONS, q.DIFFICULTE,
       (SELECT COUNT(*) FROM QUESTION qu WHERE qu.QCM_ID = q.ID) AS NB_QUESTIONS_SAISIES
  FROM QCM q
  JOIN DOCUMENT d ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID;

-- Questions d'un QCM, SANS la bonne réponse (passage du QCM) ----------
CREATE OR REPLACE VIEW v_qcm_questions AS
SELECT qu.ID AS QUESTION_ID, qu.QCM_ID, m.UTILISATEUR_ID,
       ROW_NUMBER() OVER (PARTITION BY qu.QCM_ID ORDER BY qu.ID) AS NUMERO,
       qu.ENONCE
  FROM QUESTION qu
  JOIN QCM q      ON q.ID = qu.QCM_ID
  JOIN DOCUMENT d ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID;

-- Choix proposés : la colonne EST_CORRECT n'est volontairement pas exposée
CREATE OR REPLACE VIEW v_qcm_choix AS
SELECT ch.ID AS CHOIX_ID, ch.QUESTION_ID, qu.QCM_ID, m.UTILISATEUR_ID,
       CHR(64 + ROW_NUMBER() OVER (PARTITION BY ch.QUESTION_ID ORDER BY ch.ID)) AS LETTRE,
       ch.LIBELLE
  FROM CHOIX ch
  JOIN QUESTION qu ON qu.ID = ch.QUESTION_ID
  JOIN QCM q       ON q.ID = qu.QCM_ID
  JOIN DOCUMENT d  ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m   ON m.ID = d.MATIERE_ID;

-- Tentatives -----------------------------------------------------------
CREATE OR REPLACE VIEW v_tentatives AS
SELECT t.ID AS TENTATIVE_ID, t.QCM_ID, t.UTILISATEUR_ID,
       q.TITRE AS QCM, q.DOCUMENT_ID, d.TITRE AS DOCUMENT, m.NOM AS MATIERE,
       t.DATE_DEBUT, t.SCORE, t.STATUT,
       (SELECT COUNT(*) FROM REPONSE r WHERE r.TENTATIVE_ID = t.ID)   AS NB_REPONSES,
       (SELECT COUNT(*) FROM QUESTION qu WHERE qu.QCM_ID = t.QCM_ID)  AS NB_QUESTIONS
  FROM TENTATIVE t
  JOIN QCM q      ON q.ID = t.QCM_ID
  JOIN DOCUMENT d ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID;

-- Correction d'une tentative : visible uniquement quand elle est
-- TERMINEE, pour qu'un étudiant ne puisse pas lire les bonnes réponses
-- pendant le QCM. Les questions sans réponse apparaissent aussi.
CREATE OR REPLACE VIEW v_correction AS
SELECT t.ID AS TENTATIVE_ID, t.UTILISATEUR_ID, qu.ID AS QUESTION_ID,
       ROW_NUMBER() OVER (PARTITION BY t.ID ORDER BY qu.ID) AS NUMERO,
       qu.ENONCE, qu.EXPLICATION,
       r.CHOIX_ID           AS CHOIX_DONNE_ID,
       cd.LIBELLE           AS CHOIX_DONNE,
       cb.ID                AS BONNE_REPONSE_ID,
       cb.LIBELLE           AS BONNE_REPONSE,
       NVL(r.EST_JUSTE, 0)  AS EST_JUSTE,
       ch.NUM_PAGE
  FROM TENTATIVE t
  JOIN QUESTION qu    ON qu.QCM_ID = t.QCM_ID
  JOIN CHOIX cb       ON cb.QUESTION_ID = qu.ID AND cb.EST_CORRECT = 1
  LEFT JOIN REPONSE r ON r.TENTATIVE_ID = t.ID AND r.QUESTION_ID = qu.ID
  LEFT JOIN CHOIX cd  ON cd.ID = r.CHOIX_ID
  LEFT JOIN CHUNK ch  ON ch.ID = qu.CHUNK_SOURCE_ID
 WHERE t.STATUT = 'TERMINEE';

-- Cartes de révision (toutes, dues ou non) avec la matière ------------
CREATE OR REPLACE VIEW v_cartes AS
SELECT c.ID AS CARTE_ID, c.UTILISATEUR_ID, c.QUESTION_ID, qu.ENONCE,
       m.NOM AS MATIERE, m.COULEUR,
       c.FACILITE, c.INTERVALLE_JOURS, c.REPETITIONS, c.PROCHAINE_DATE,
       CASE WHEN c.PROCHAINE_DATE <= TRUNC(SYSDATE) THEN 1 ELSE 0 END AS EST_DUE
  FROM CARTE_REVISION c
  JOIN QUESTION qu ON qu.ID = c.QUESTION_ID
  JOIN QCM q       ON q.ID = qu.QCM_ID
  JOIN DOCUMENT d  ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m   ON m.ID = d.MATIERE_ID;

-- =====================================================================
-- 3. Vue matérialisée des statistiques globales
--    REFRESH COMPLETE ON DEMAND : recalculée entièrement, uniquement
--    quand on le demande (job de nuit ou bouton admin). Les compteurs
--    globaux parcourent toutes les tables : les stocker évite de refaire
--    ces COUNT à chaque affichage. Un rafraîchissement FAST demanderait
--    des journaux de vue matérialisée sur toutes les tables, inutile
--    pour des chiffres mis à jour une fois par jour.
-- =====================================================================
DROP MATERIALIZED VIEW IF EXISTS mv_stats_globales;

CREATE MATERIALIZED VIEW mv_stats_globales
    BUILD IMMEDIATE
    REFRESH COMPLETE ON DEMAND
AS
-- une vue en ligne d'agrégats par table, jointes entre elles (chacune
-- renvoie une seule ligne) : une vue matérialisée n'accepte pas de
-- sous-requête scalaire dans le SELECT (ORA-22818)
SELECT u.NB_UTILISATEURS, u.NB_ETUDIANTS, m.NB_MATIERES,
       d.NB_DOCUMENTS, d.NB_DOCUMENTS_INDEXES,
       c.NB_PASSAGES, c.NB_PASSAGES_VECTORISES,
       f.NB_FICHES, q.NB_QCM, qu.NB_QUESTIONS,
       t.NB_TENTATIVES_TERMINEES, t.SCORE_MOYEN_GLOBAL,
       cr.NB_CARTES, cr.NB_CARTES_DUES, h.NB_REVISIONS_7J,
       SYSTIMESTAMP AS DATE_CALCUL
  FROM (SELECT COUNT(*) AS NB_UTILISATEURS,
               COUNT(CASE WHEN ROLE = 'ETUDIANT' THEN 1 END) AS NB_ETUDIANTS
          FROM UTILISATEUR) u
 CROSS JOIN (SELECT COUNT(*) AS NB_MATIERES FROM MATIERE) m
 CROSS JOIN (SELECT COUNT(*) AS NB_DOCUMENTS,
                    COUNT(CASE WHEN STATUT = 'INDEXE' THEN 1 END) AS NB_DOCUMENTS_INDEXES
               FROM DOCUMENT) d
 CROSS JOIN (SELECT COUNT(*) AS NB_PASSAGES,
                    COUNT(CASE WHEN EMBEDDING IS NOT NULL THEN 1 END) AS NB_PASSAGES_VECTORISES
               FROM CHUNK) c
 CROSS JOIN (SELECT COUNT(*) AS NB_FICHES FROM FICHE) f
 CROSS JOIN (SELECT COUNT(*) AS NB_QCM FROM QCM) q
 CROSS JOIN (SELECT COUNT(*) AS NB_QUESTIONS FROM QUESTION) qu
 CROSS JOIN (SELECT COUNT(*) AS NB_TENTATIVES_TERMINEES,
                    ROUND(AVG(SCORE), 2) AS SCORE_MOYEN_GLOBAL
               FROM TENTATIVE WHERE STATUT = 'TERMINEE') t
 CROSS JOIN (SELECT COUNT(*) AS NB_CARTES,
                    COUNT(CASE WHEN PROCHAINE_DATE <= TRUNC(SYSDATE) THEN 1 END) AS NB_CARTES_DUES
               FROM CARTE_REVISION) cr
 CROSS JOIN (SELECT COUNT(*) AS NB_REVISIONS_7J
               FROM HISTORIQUE_REVISION
              WHERE DATE_REVISION >= TRUNC(SYSDATE) - 6) h;

COMMENT ON MATERIALIZED VIEW mv_stats_globales IS 'Statistiques globales de la plateforme, recalculées chaque nuit par JOB_CARTES_DU_JOUR';

-- =====================================================================
-- 4. Package pkg_recherche : recherche sémantique des passages
-- =====================================================================
CREATE OR REPLACE PACKAGE pkg_recherche AS

    c_err_parametre_invalide  CONSTANT PLS_INTEGER := -20041;

    -- -----------------------------------------------------------------
    -- Recherche exacte ou approchée ?
    -- Une recherche approchée (FETCH APPROX) passe par l'index IVF
    -- idx_chunk_vec : elle n'explore que les partitions dont le centroïde
    -- est proche de la question. Elle n'est rentable que sur beaucoup de
    -- vecteurs : Oracle signale lui-même qu'en dessous d'environ 10 000
    -- vecteurs, les centroïdes de l'index sont mal calculés et la
    -- précision baisse. RevisIA aura quelques centaines de passages :
    -- comparer la question à tous les vecteurs (recherche exacte)
    -- prend alors quelques millisecondes et donne toujours les vrais k
    -- plus proches voisins. Le package choisit donc :
    --   moins de c_seuil_approx vecteurs  -> recherche EXACTE
    --   au-delà                           -> recherche APPROCHEE (index)
    -- Le paramètre p_mode permet de forcer l'un ou l'autre (mesures de
    -- performance de 08_performance.sql).
    -- Attention : sous Oracle 23.26, un simple FETCH FIRST (sans mot-clé)
    -- laisse l'optimiseur passer par l'index IVF dès qu'il existe, donc
    -- faire une recherche approchée. Seul FETCH EXACT FIRST garantit le
    -- parcours complet (vérifié par EXPLAIN PLAN dans 08_performance.sql).
    -- -----------------------------------------------------------------
    c_seuil_approx  CONSTANT PLS_INTEGER := 10000;

    -- Mode qui serait utilisé maintenant : 'EXACTE' ou 'APPROCHEE'
    FUNCTION mode_recherche RETURN VARCHAR2;

    -- k passages les plus proches de p_embedding (distance COSINE).
    -- p_document_id NULL = recherche dans tous les documents.
    -- p_mode : 'AUTO' (seuil), 'EXACTE' ou 'APPROCHEE'.
    -- Colonnes : CHUNK_ID, DOCUMENT_ID, DOCUMENT, NUM_PAGE, ORDRE,
    --            CONTENU, DISTANCE, SIMILARITE
    FUNCTION rechercher_passages (
        p_embedding    IN VECTOR,
        p_document_id  IN DOCUMENT.ID%TYPE DEFAULT NULL,
        p_k            IN PLS_INTEGER      DEFAULT 5,
        p_mode         IN VARCHAR2         DEFAULT 'AUTO') RETURN SYS_REFCURSOR;

    -- p_k passages représentatifs d'un document, pour générer une fiche :
    -- le document est découpé en p_k segments consécutifs (NTILE), et
    -- dans chaque segment on garde le passage le plus proche du
    -- « centre » sémantique du document (moyenne des vecteurs, AVG).
    -- On couvre ainsi tout le cours, avec les passages les plus typiques.
    -- Mêmes colonnes que rechercher_passages, triées dans l'ordre du texte.
    FUNCTION passages_representatifs (
        p_document_id  IN DOCUMENT.ID%TYPE,
        p_k            IN PLS_INTEGER DEFAULT 8) RETURN SYS_REFCURSOR;

END pkg_recherche;
/

CREATE OR REPLACE PACKAGE BODY pkg_recherche AS

    -- -----------------------------------------------------------------
    FUNCTION mode_recherche RETURN VARCHAR2 IS
        v_nb PLS_INTEGER;
    BEGIN
        -- on s'arrête dès que le seuil est atteint : pas besoin de
        -- compter toute la table pour savoir qu'elle le dépasse
        SELECT COUNT(*) INTO v_nb
          FROM (SELECT 1 FROM CHUNK
                 WHERE EMBEDDING IS NOT NULL
                 FETCH FIRST c_seuil_approx ROWS ONLY);
        RETURN CASE WHEN v_nb >= c_seuil_approx THEN 'APPROCHEE' ELSE 'EXACTE' END;
    END mode_recherche;

    -- -----------------------------------------------------------------
    FUNCTION rechercher_passages (
        p_embedding    IN VECTOR,
        p_document_id  IN DOCUMENT.ID%TYPE DEFAULT NULL,
        p_k            IN PLS_INTEGER      DEFAULT 5,
        p_mode         IN VARCHAR2         DEFAULT 'AUTO') RETURN SYS_REFCURSOR
    IS
        v_mode    VARCHAR2(10) := UPPER(p_mode);
        v_sql     VARCHAR2(2000);
        v_curseur SYS_REFCURSOR;
    BEGIN
        IF p_embedding IS NULL OR p_k IS NULL OR p_k NOT BETWEEN 1 AND 50 THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Recherche : vecteur obligatoire et k entre 1 et 50');
        END IF;
        IF v_mode = 'AUTO' THEN
            v_mode := mode_recherche;
        ELSIF v_mode NOT IN ('EXACTE', 'APPROCHEE') THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Mode de recherche inconnu : ' || p_mode);
        END IF;

        -- SQL dynamique : le filtre sur le document et le mot APPROX ou
        -- EXACT ne sont ajoutés que si besoin. Les valeurs (vecteur, document, k)
        -- passent toujours par des variables liées (:v, :doc, :k) et
        -- jamais par concaténation : pas d'injection SQL possible, et
        -- Oracle réutilise le plan d'exécution d'un appel à l'autre.
        v_sql :=
            'SELECT c.ID AS CHUNK_ID, c.DOCUMENT_ID, d.TITRE AS DOCUMENT, '
         || '       c.NUM_PAGE, c.ORDRE, c.CONTENU, '
         || '       ROUND(VECTOR_DISTANCE(c.EMBEDDING, :v1, COSINE), 4) AS DISTANCE, '
         || '       ROUND(1 - VECTOR_DISTANCE(c.EMBEDDING, :v2, COSINE), 4) AS SIMILARITE '
         || '  FROM CHUNK c JOIN DOCUMENT d ON d.ID = c.DOCUMENT_ID '
         || ' WHERE c.EMBEDDING IS NOT NULL ';
        IF p_document_id IS NOT NULL THEN
            v_sql := v_sql || ' AND c.DOCUMENT_ID = :doc ';
        END IF;
        v_sql := v_sql
         || ' ORDER BY VECTOR_DISTANCE(c.EMBEDDING, :v3, COSINE) '
         || CASE WHEN v_mode = 'APPROCHEE'
                 THEN ' FETCH APPROX FIRST :k ROWS ONLY'
                 ELSE ' FETCH EXACT FIRST :k ROWS ONLY' END;

        -- liaison par position : une valeur par marqueur, dans l'ordre
        IF p_document_id IS NOT NULL THEN
            OPEN v_curseur FOR v_sql
                USING p_embedding, p_embedding, p_document_id, p_embedding, p_k;
        ELSE
            OPEN v_curseur FOR v_sql
                USING p_embedding, p_embedding, p_embedding, p_k;
        END IF;
        RETURN v_curseur;
    END rechercher_passages;

    -- -----------------------------------------------------------------
    FUNCTION passages_representatifs (
        p_document_id  IN DOCUMENT.ID%TYPE,
        p_k            IN PLS_INTEGER DEFAULT 8) RETURN SYS_REFCURSOR
    IS
        v_centre  VECTOR;
        v_curseur SYS_REFCURSOR;
    BEGIN
        IF p_k IS NULL OR p_k NOT BETWEEN 1 AND 50 THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide, 'k doit être entre 1 et 50');
        END IF;
        -- centre sémantique du document (NULL si aucun vecteur). AVG
        -- calcule en FLOAT64 : on revient en FLOAT32, sinon
        -- VECTOR_DISTANCE refuse de comparer deux formats (ORA-51812)
        SELECT TO_VECTOR(AVG(EMBEDDING), 384, FLOAT32) INTO v_centre
          FROM CHUNK
         WHERE DOCUMENT_ID = p_document_id AND EMBEDDING IS NOT NULL;

        -- sans vecteur, la distance vaut NULL : NULLS LAST et ORDRE
        -- prennent alors simplement le premier passage de chaque segment
        OPEN v_curseur FOR
            SELECT CHUNK_ID, DOCUMENT_ID, DOCUMENT, NUM_PAGE, ORDRE, CONTENU,
                   ROUND(DISTANCE, 4) AS DISTANCE,
                   ROUND(1 - DISTANCE, 4) AS SIMILARITE
              FROM (SELECT s.*,
                           ROW_NUMBER() OVER (PARTITION BY s.SEGMENT
                                              ORDER BY s.DISTANCE NULLS LAST, s.ORDRE) AS RANG
                      FROM (SELECT c.ID AS CHUNK_ID, c.DOCUMENT_ID, d.TITRE AS DOCUMENT,
                                   c.NUM_PAGE, c.ORDRE, c.CONTENU,
                                   VECTOR_DISTANCE(c.EMBEDDING, v_centre, COSINE) AS DISTANCE,
                                   NTILE(p_k) OVER (ORDER BY c.ORDRE) AS SEGMENT
                              FROM CHUNK c
                              JOIN DOCUMENT d ON d.ID = c.DOCUMENT_ID
                             WHERE c.DOCUMENT_ID = p_document_id) s)
             WHERE RANG = 1
             ORDER BY ORDRE;
        RETURN v_curseur;
    END passages_representatifs;

END pkg_recherche;
/

-- =====================================================================
-- 5. Package pkg_compte : inscription, connexion et matières
--    Le backend calcule le hachage bcrypt ; la base ne voit jamais le
--    mot de passe en clair. Le hachage ne sort de la base que par
--    trouver_par_email, et aucune vue ne l'expose.
-- =====================================================================
CREATE OR REPLACE PACKAGE pkg_compte AS

    c_err_email_utilise       CONSTANT PLS_INTEGER := -20040;
    c_err_parametre_invalide  CONSTANT PLS_INTEGER := -20041;
    c_err_utilisateur_inconnu CONSTANT PLS_INTEGER := -20042;
    c_err_matiere_inconnue    CONSTANT PLS_INTEGER := -20043;

    e_email_utilise        EXCEPTION;
    e_parametre_invalide   EXCEPTION;
    e_utilisateur_inconnu  EXCEPTION;
    e_matiere_inconnue     EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_email_utilise,       -20040);
    PRAGMA EXCEPTION_INIT(e_parametre_invalide,  -20041);
    PRAGMA EXCEPTION_INIT(e_utilisateur_inconnu, -20042);
    PRAGMA EXCEPTION_INIT(e_matiere_inconnue,    -20043);

    PROCEDURE inscrire (
        p_nom   IN  UTILISATEUR.NOM%TYPE,
        p_email IN  UTILISATEUR.EMAIL%TYPE,
        p_hash  IN  UTILISATEUR.MOT_DE_PASSE_HASH%TYPE,
        p_id    OUT UTILISATEUR.ID%TYPE);

    -- Colonnes : ID, NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE (0 ou 1 ligne)
    FUNCTION trouver_par_email (
        p_email IN UTILISATEUR.EMAIL%TYPE) RETURN SYS_REFCURSOR;

    PROCEDURE creer_matiere (
        p_utilisateur_id IN  MATIERE.UTILISATEUR_ID%TYPE,
        p_nom            IN  MATIERE.NOM%TYPE,
        p_couleur        IN  MATIERE.COULEUR%TYPE,
        p_id             OUT MATIERE.ID%TYPE);

    -- Supprime la matière et tout son contenu (cascade) si elle
    -- appartient bien à p_utilisateur_id
    PROCEDURE supprimer_matiere (
        p_matiere_id     IN MATIERE.ID%TYPE,
        p_utilisateur_id IN MATIERE.UTILISATEUR_ID%TYPE);

END pkg_compte;
/

CREATE OR REPLACE PACKAGE BODY pkg_compte AS

    PROCEDURE inscrire (
        p_nom   IN  UTILISATEUR.NOM%TYPE,
        p_email IN  UTILISATEUR.EMAIL%TYPE,
        p_hash  IN  UTILISATEUR.MOT_DE_PASSE_HASH%TYPE,
        p_id    OUT UTILISATEUR.ID%TYPE)
    IS
        v_email UTILISATEUR.EMAIL%TYPE := LOWER(TRIM(p_email));
    BEGIN
        IF TRIM(p_nom) IS NULL OR p_hash IS NULL
           OR NOT REGEXP_LIKE(v_email, '^[^@ ]+@[^@ ]+\.[a-z]{2,}$') THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Nom, e-mail valide et mot de passe sont obligatoires');
        END IF;
        -- l'inscription crée toujours un ETUDIANT : un ADMIN n'est créé
        -- que par un script exécuté en REVISIA
        INSERT INTO UTILISATEUR (NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE)
        VALUES (TRIM(p_nom), v_email, p_hash, 'ETUDIANT')
        RETURNING ID INTO p_id;
    EXCEPTION
        -- la contrainte UNIQUE sur EMAIL tranche, même si deux
        -- inscriptions arrivent en même temps
        WHEN DUP_VAL_ON_INDEX THEN
            RAISE_APPLICATION_ERROR(c_err_email_utilise,
                'L''adresse ' || v_email || ' est déjà utilisée');
    END inscrire;

    FUNCTION trouver_par_email (
        p_email IN UTILISATEUR.EMAIL%TYPE) RETURN SYS_REFCURSOR
    IS
        v_curseur SYS_REFCURSOR;
    BEGIN
        OPEN v_curseur FOR
            SELECT ID, NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE
              FROM UTILISATEUR
             WHERE EMAIL = LOWER(TRIM(p_email));
        RETURN v_curseur;
    END trouver_par_email;

    PROCEDURE creer_matiere (
        p_utilisateur_id IN  MATIERE.UTILISATEUR_ID%TYPE,
        p_nom            IN  MATIERE.NOM%TYPE,
        p_couleur        IN  MATIERE.COULEUR%TYPE,
        p_id             OUT MATIERE.ID%TYPE)
    IS
        v_nb PLS_INTEGER;
    BEGIN
        IF TRIM(p_nom) IS NULL
           OR (p_couleur IS NOT NULL AND NOT REGEXP_LIKE(p_couleur, '^#[0-9A-Fa-f]{6}$')) THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Nom de matière obligatoire, couleur au format #RRGGBB');
        END IF;
        SELECT COUNT(*) INTO v_nb FROM UTILISATEUR WHERE ID = p_utilisateur_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_utilisateur_inconnu,
                'Utilisateur ' || p_utilisateur_id || ' inexistant');
        END IF;
        INSERT INTO MATIERE (UTILISATEUR_ID, NOM, COULEUR)
        VALUES (p_utilisateur_id, TRIM(p_nom), NVL(UPPER(p_couleur), '#4F46E5'))
        RETURNING ID INTO p_id;
    END creer_matiere;

    PROCEDURE supprimer_matiere (
        p_matiere_id     IN MATIERE.ID%TYPE,
        p_utilisateur_id IN MATIERE.UTILISATEUR_ID%TYPE)
    IS
    BEGIN
        DELETE FROM MATIERE
         WHERE ID = p_matiere_id AND UTILISATEUR_ID = p_utilisateur_id;
        IF SQL%ROWCOUNT = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_matiere_inconnue,
                'Matière ' || p_matiere_id || ' inexistante pour cet utilisateur');
        END IF;
    END supprimer_matiere;

END pkg_compte;
/

-- Arrêt si un des objets ci-dessus est invalide (SQL*Plus ne s'arrête
-- pas sur une erreur de compilation, il affiche seulement un avertissement)
DECLARE
    v_nb PLS_INTEGER;
BEGIN
    FOR r IN (SELECT NAME, TYPE, LINE, TEXT FROM USER_ERRORS
               WHERE NAME IN ('F_SERIE_REVISION', 'PKG_RECHERCHE', 'PKG_COMPTE')
               ORDER BY NAME, TYPE, SEQUENCE) LOOP
        DBMS_OUTPUT.PUT_LINE(r.NAME || ' ' || r.TYPE || ' ligne ' || r.LINE || ' : ' || r.TEXT);
    END LOOP;
    SELECT COUNT(*) INTO v_nb FROM USER_OBJECTS WHERE STATUS <> 'VALID' AND OBJECT_TYPE <> 'MATERIALIZED VIEW';
    IF v_nb > 0 THEN
        RAISE_APPLICATION_ERROR(-20099, v_nb || ' objet(s) invalide(s) dans le schéma');
    END IF;
END;
/

-- =====================================================================
-- 6. Job DBMS_SCHEDULER : rafraîchit la vue matérialisée chaque nuit à
--    2 h (heure de Tunis : le conteneur est en UTC, le fuseau est donc
--    donné explicitement dans start_date et sert au calcul des
--    répétitions). À 2 h, NB_CARTES_DUES donne les cartes du jour.
-- =====================================================================
BEGIN
    DBMS_SCHEDULER.DROP_JOB('JOB_CARTES_DU_JOUR', force => TRUE);
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE <> -27475 THEN RAISE; END IF;   -- job inexistant
END;
/

BEGIN
    DBMS_SCHEDULER.CREATE_JOB(
        job_name        => 'JOB_CARTES_DU_JOUR',
        job_type        => 'PLSQL_BLOCK',
        job_action      => 'BEGIN DBMS_MVIEW.REFRESH(''MV_STATS_GLOBALES'', ''C''); END;',
        start_date      => TO_TIMESTAMP_TZ(TO_CHAR(TRUNC(SYSDATE) + 1, 'YYYY-MM-DD')
                                           || ' 02:00:00 Africa/Tunis',
                                           'YYYY-MM-DD HH24:MI:SS TZR'),
        repeat_interval => 'FREQ=DAILY;BYHOUR=2;BYMINUTE=0;BYSECOND=0',
        enabled         => TRUE,
        comments        => 'RevisIA : recalcul nocturne de MV_STATS_GLOBALES (cartes du jour)');
END;
/

-- =====================================================================
-- 7. Rôles et utilisateur applicatif
--    Principe du moindre privilège : le backend se connecte avec
--    REVISIA_APP, qui ne possède aucune table et n'a reçu que
--    role_etudiant : EXECUTE sur les packages et SELECT sur les vues.
--    Un INSERT direct dans une table est donc refusé par Oracle
--    lui-même (ORA-00942), même en cas de faille dans le backend.
--    Les packages s'exécutent avec les droits de leur propriétaire
--    (AUTHID DEFINER par défaut) : ils peuvent écrire dans les tables
--    à la place de REVISIA_APP, mais uniquement selon leurs règles.
--    role_admin ajoute la lecture du journal d'audit et des tables.
-- =====================================================================
-- Les rôles sont créés seulement s'ils manquent (CREATE ROLE n'a pas
-- de IF NOT EXISTS, et DROP ROLE IF EXISTS lève ORA-01924) : on
-- interroge le dictionnaire. Ne pas les supprimer permet de relancer ce
-- script seul sans perdre les droits accordés par 09_parametres.sql.
-- Les GRANT ci-dessous sont sans effet s'ils existent déjà.
DECLARE
    v_nb PLS_INTEGER;
BEGIN
    FOR r IN (SELECT 'ROLE_ETUDIANT' AS ROLE FROM DUAL UNION ALL SELECT 'ROLE_ADMIN' FROM DUAL) LOOP
        SELECT COUNT(*) INTO v_nb FROM DBA_ROLES WHERE ROLE = r.ROLE;
        IF v_nb = 0 THEN
            EXECUTE IMMEDIATE 'CREATE ROLE ' || r.ROLE;
        END IF;
    END LOOP;
END;
/

-- packages et fonctions appelés par le backend
GRANT EXECUTE ON pkg_document    TO role_etudiant;
GRANT EXECUTE ON pkg_qcm         TO role_etudiant;
GRANT EXECUTE ON pkg_revision    TO role_etudiant;
GRANT EXECUTE ON pkg_recherche   TO role_etudiant;
GRANT EXECUTE ON pkg_compte      TO role_etudiant;
GRANT EXECUTE ON f_taux_reussite TO role_etudiant;
GRANT EXECUTE ON f_serie_revision TO role_etudiant;

-- vues de lecture
GRANT SELECT ON v_progression_matiere TO role_etudiant;
GRANT SELECT ON v_tableau_bord        TO role_etudiant;
GRANT SELECT ON v_activite_7j         TO role_etudiant;
GRANT SELECT ON v_documents           TO role_etudiant;
GRANT SELECT ON v_passages            TO role_etudiant;
GRANT SELECT ON v_fiches              TO role_etudiant;
GRANT SELECT ON v_qcm                 TO role_etudiant;
GRANT SELECT ON v_qcm_questions       TO role_etudiant;
GRANT SELECT ON v_qcm_choix           TO role_etudiant;
GRANT SELECT ON v_tentatives          TO role_etudiant;
GRANT SELECT ON v_correction          TO role_etudiant;
GRANT SELECT ON v_cartes              TO role_etudiant;
GRANT SELECT ON mv_stats_globales     TO role_etudiant;

-- l'administrateur a tout ce qu'a l'étudiant, plus la lecture des tables
-- (consultation seulement : aucune écriture directe, même pour lui)
GRANT role_etudiant TO role_admin;
BEGIN
    FOR r IN (SELECT TABLE_NAME FROM USER_TABLES
               WHERE TABLE_NAME NOT LIKE 'MLOG$%' AND TABLE_NAME NOT LIKE 'RUPD$%'
                 AND TABLE_NAME <> 'MV_STATS_GLOBALES') LOOP
        EXECUTE IMMEDIATE 'GRANT SELECT ON "' || r.TABLE_NAME || '" TO role_admin';
    END LOOP;
END;
/

-- Utilisateur REVISIA_APP. Relançable : s'il existe déjà (backend
-- peut-être connecté), on ne le supprime pas, on remet son mot de passe.
SET DEFINE ON
DECLARE
    v_mdp  VARCHAR2(128) := '&mdp_app';
    v_nb   PLS_INTEGER;
BEGIN
    IF v_mdp IS NULL OR LENGTH(v_mdp) < 8 THEN
        RAISE_APPLICATION_ERROR(-20044,
            'Mot de passe de REVISIA_APP absent ou trop court : passer DB_PASSWORD en argument');
    END IF;
    IF INSTR(v_mdp, '"') > 0 THEN
        RAISE_APPLICATION_ERROR(-20044, 'Le mot de passe ne doit pas contenir de guillemet');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM ALL_USERS WHERE USERNAME = 'REVISIA_APP';
    IF v_nb = 0 THEN
        EXECUTE IMMEDIATE 'CREATE USER REVISIA_APP IDENTIFIED BY "' || v_mdp || '"';
        DBMS_OUTPUT.PUT_LINE('Utilisateur REVISIA_APP créé');
    ELSE
        EXECUTE IMMEDIATE 'ALTER USER REVISIA_APP IDENTIFIED BY "' || v_mdp || '" ACCOUNT UNLOCK';
        DBMS_OUTPUT.PUT_LINE('Utilisateur REVISIA_APP existant : mot de passe mis à jour');
    END IF;
END;
/
SET DEFINE OFF
UNDEFINE mdp_app

GRANT CREATE SESSION TO REVISIA_APP;
GRANT role_etudiant TO REVISIA_APP;
ALTER USER REVISIA_APP DEFAULT ROLE ALL;

-- =====================================================================
-- 8. Tests
-- =====================================================================
PROMPT
PROMPT === Tests de 07_vues_recherche_securite.sql ===

-- 8.1 Objets de structure (vue matérialisée, job, rôles). Faits avant
--     les tests de données, car DBMS_MVIEW.REFRESH valide la transaction.
DECLARE
    v_nb      PLS_INTEGER;
    v_texte   VARCHAR2(200);
    v_avant   DATE;
    v_apres   DATE;
    v_echecs  PLS_INTEGER := 0;
    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            v_echecs := v_echecs + 1;
        END IF;
    END verifier;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM mv_stats_globales;
    verifier(v_nb = 1, 'mv_stats_globales contient une ligne');

    SELECT LAST_REFRESH_DATE INTO v_avant FROM USER_MVIEWS WHERE MVIEW_NAME = 'MV_STATS_GLOBALES';
    DBMS_SESSION.SLEEP(1);
    -- exécution immédiate du job dans la session, comme le ferait le planificateur
    DBMS_SCHEDULER.RUN_JOB('JOB_CARTES_DU_JOUR', use_current_session => TRUE);
    SELECT LAST_REFRESH_DATE INTO v_apres FROM USER_MVIEWS WHERE MVIEW_NAME = 'MV_STATS_GLOBALES';
    verifier(v_apres > v_avant, 'JOB_CARTES_DU_JOUR rafraîchit la vue matérialisée');

    SELECT ENABLED || ' ' || REPEAT_INTERVAL INTO v_texte
      FROM USER_SCHEDULER_JOBS WHERE JOB_NAME = 'JOB_CARTES_DU_JOUR';
    verifier(v_texte = 'TRUE FREQ=DAILY;BYHOUR=2;BYMINUTE=0;BYSECOND=0',
             'job actif, chaque nuit à 2 h');

    SELECT NB_CARTES_DUES INTO v_nb FROM mv_stats_globales;
    verifier(v_nb = 5, 'mv_stats_globales : 5 cartes dues (données de test)');

    SELECT COUNT(*) INTO v_nb FROM DBA_ROLE_PRIVS
     WHERE GRANTEE = 'REVISIA_APP' AND GRANTED_ROLE = 'ROLE_ETUDIANT';
    verifier(v_nb = 1, 'REVISIA_APP a role_etudiant');
    SELECT COUNT(*) INTO v_nb FROM DBA_ROLE_PRIVS
     WHERE GRANTEE = 'REVISIA_APP' AND GRANTED_ROLE <> 'ROLE_ETUDIANT';
    verifier(v_nb = 0, 'REVISIA_APP n''a aucun autre rôle');
    SELECT COUNT(*) INTO v_nb FROM DBA_TAB_PRIVS
     WHERE GRANTEE = 'ROLE_ETUDIANT' AND TYPE = 'TABLE' AND PRIVILEGE <> 'SELECT';
    verifier(v_nb = 0, 'role_etudiant n''a aucun droit d''écriture sur une table');
    SELECT COUNT(*) INTO v_nb FROM DBA_TAB_PRIVS p
     WHERE p.GRANTEE = 'ROLE_ETUDIANT'
       AND p.TABLE_NAME IN (SELECT TABLE_NAME FROM USER_TABLES WHERE TABLE_NAME <> 'MV_STATS_GLOBALES');
    verifier(v_nb = 0, 'role_etudiant ne lit aucune table directement');

    IF v_echecs > 0 THEN
        RAISE_APPLICATION_ERROR(-20098, v_echecs || ' test(s) en échec');
    END IF;
END;
/

-- 8.2 Vues, pkg_recherche et pkg_compte sur les données de test.
--     Tout est annulé par le ROLLBACK final.
DECLARE
    v_nb      PLS_INTEGER;
    v_num     NUMBER;
    v_texte   VARCHAR2(4000);
    v_id      NUMBER;
    v_curseur SYS_REFCURSOR;
    v_vecteur VARCHAR2(4000);
    v_echecs  PLS_INTEGER := 0;
    -- une ligne renvoyée par pkg_recherche
    v_chunk   NUMBER;
    v_doc     NUMBER;
    v_titre   VARCHAR2(255);
    v_page    NUMBER;
    v_ordre   NUMBER;
    v_contenu CLOB;
    v_dist    NUMBER;
    v_sim     NUMBER;
    v_role    VARCHAR2(20);
    v_hash    VARCHAR2(255);

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            v_echecs := v_echecs + 1;
        END IF;
    END verifier;

    -- vecteur « un seul 1 » à la position p (vecteurs orthogonaux :
    -- distance COSINE 0 avec lui-même, 1 avec tous les autres)
    FUNCTION vecteur_unitaire (p IN PLS_INTEGER) RETURN VARCHAR2 IS
        v VARCHAR2(4000) := '[';
    BEGIN
        FOR j IN 1 .. 384 LOOP
            v := v || CASE WHEN j = p THEN '1' ELSE '0' END
                   || CASE WHEN j < 384 THEN ',' END;
        END LOOP;
        RETURN v || ']';
    END vecteur_unitaire;
BEGIN
    -- v_progression_matiere (matière 1 : QCM 1, tentatives 40 et 80)
    SELECT NB_TENTATIVES, SCORE_MOYEN, CARTES_DUES INTO v_nb, v_num, v_id
      FROM v_progression_matiere WHERE MATIERE_ID = 1;
    verifier(v_nb = 2 AND v_num = 60 AND v_id = 3,
             'v_progression_matiere : matière 1 = 2 tentatives, moyenne 60, 3 cartes dues');
    SELECT NB_TENTATIVES, CARTES_DUES, STATUT INTO v_nb, v_id, v_texte
      FROM v_progression_matiere WHERE MATIERE_ID = 2;
    verifier(v_nb = 0 AND v_id = 2 AND v_texte = 'NOUVELLE',
             'v_progression_matiere : tentative EN_COURS ignorée, statut NOUVELLE');
    SELECT COUNT(*) INTO v_nb FROM v_progression_matiere;
    verifier(v_nb = 4, 'v_progression_matiere : une ligne par matière, sans doublon');

    -- v_tableau_bord et v_activite_7j (historique : jours -1 à -6)
    SELECT CARTES_DUES, TAUX_REUSSITE, SERIE_JOURS INTO v_nb, v_num, v_id
      FROM v_tableau_bord WHERE UTILISATEUR_ID = 2;
    verifier(v_nb = 5 AND v_num = 60 AND v_id = 6,
             'v_tableau_bord : 5 cartes dues, 60 % de réussite, série de 6 jours');
    SELECT COUNT(*), SUM(NB_CARTES) INTO v_nb, v_id
      FROM v_activite_7j WHERE UTILISATEUR_ID = 2;
    verifier(v_nb = 7 AND v_id = 11, 'v_activite_7j : 7 jours, 11 cartes revues');

    -- une révision aujourd'hui prolonge la série à 7 jours
    pkg_revision.maj_carte_sm2(2, 4);
    verifier(f_serie_revision(2) = 7, 'f_serie_revision : la révision du jour prolonge la série');

    -- correction masquée pendant une tentative en cours
    SELECT COUNT(*) INTO v_nb FROM v_correction WHERE TENTATIVE_ID = 3;
    verifier(v_nb = 0, 'v_correction : rien pour une tentative EN_COURS');
    SELECT COUNT(*) INTO v_nb FROM v_correction WHERE TENTATIVE_ID = 1;
    verifier(v_nb = 5, 'v_correction : 5 questions corrigées pour une tentative terminée');

    -- recherche vectorielle : vecteurs de test sur les documents 1 et 2
    -- (une fonction locale ne peut pas être appelée dans un ordre SQL :
    -- le vecteur est d'abord calculé dans une variable)
    FOR r IN (SELECT ID FROM CHUNK WHERE DOCUMENT_ID IN (1, 2)) LOOP
        v_vecteur := vecteur_unitaire(r.ID);
        UPDATE CHUNK SET EMBEDDING = TO_VECTOR(v_vecteur, 384, FLOAT32)
         WHERE ID = r.ID;
    END LOOP;
    verifier(pkg_recherche.mode_recherche = 'EXACTE',
             'mode_recherche : EXACTE sous le seuil de 10 000 vecteurs');

    v_vecteur := vecteur_unitaire(3);
    v_curseur := pkg_recherche.rechercher_passages(TO_VECTOR(v_vecteur, 384, FLOAT32), NULL, 3);
    FETCH v_curseur INTO v_chunk, v_doc, v_titre, v_page, v_ordre, v_contenu, v_dist, v_sim;
    verifier(v_chunk = 3 AND v_dist = 0 AND v_sim = 1,
             'rechercher_passages : le passage identique arrive en tête (distance 0)');
    v_nb := 1;
    LOOP
        FETCH v_curseur INTO v_chunk, v_doc, v_titre, v_page, v_ordre, v_contenu, v_dist, v_sim;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
    END LOOP;
    CLOSE v_curseur;
    verifier(v_nb = 3, 'rechercher_passages : k = 3 lignes');

    -- filtre dynamique sur le document 2 : aucun passage du document 1
    v_curseur := pkg_recherche.rechercher_passages(TO_VECTOR(v_vecteur, 384, FLOAT32), 2, 5);
    v_nb := 0;
    v_id := 0;
    LOOP
        FETCH v_curseur INTO v_chunk, v_doc, v_titre, v_page, v_ordre, v_contenu, v_dist, v_sim;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
        IF v_doc <> 2 THEN v_id := v_id + 1; END IF;
    END LOOP;
    CLOSE v_curseur;
    verifier(v_nb = 5 AND v_id = 0, 'rechercher_passages : filtre sur le document 2 respecté');

    -- recherche approchée forcée (passe par l'index IVF)
    v_curseur := pkg_recherche.rechercher_passages(TO_VECTOR(v_vecteur, 384, FLOAT32), NULL, 3, 'APPROCHEE');
    v_nb := 0;
    LOOP
        FETCH v_curseur INTO v_chunk, v_doc, v_titre, v_page, v_ordre, v_contenu, v_dist, v_sim;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
    END LOOP;
    CLOSE v_curseur;
    verifier(v_nb = 3, 'rechercher_passages : mode APPROCHEE forcé, 3 lignes');

    BEGIN
        v_curseur := pkg_recherche.rechercher_passages(TO_VECTOR(v_vecteur, 384, FLOAT32), NULL, 3, 'N''IMPORTE');
        verifier(FALSE, 'rechercher_passages devait refuser un mode inconnu');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20041, 'rechercher_passages refuse un mode inconnu (ORA-20041)');
    END;

    -- passages représentatifs : 4 segments du document 1, dans l'ordre
    v_curseur := pkg_recherche.passages_representatifs(1, 4);
    v_nb := 0;
    v_id := -1;
    v_num := 0;
    LOOP
        FETCH v_curseur INTO v_chunk, v_doc, v_titre, v_page, v_ordre, v_contenu, v_dist, v_sim;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
        IF v_ordre <= v_id OR v_doc <> 1 THEN v_num := 1; END IF;
        v_id := v_ordre;
    END LOOP;
    CLOSE v_curseur;
    verifier(v_nb = 4 AND v_num = 0,
             'passages_representatifs : 4 passages du document, dans l''ordre du texte');
    -- document sans vecteur : un passage par segment quand même
    v_curseur := pkg_recherche.passages_representatifs(3, 8);
    v_nb := 0;
    LOOP
        FETCH v_curseur INTO v_chunk, v_doc, v_titre, v_page, v_ordre, v_contenu, v_dist, v_sim;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
    END LOOP;
    CLOSE v_curseur;
    verifier(v_nb = 8, 'passages_representatifs : fonctionne aussi sans vecteur (8 passages)');

    -- pkg_compte
    pkg_compte.inscrire('Test Étudiant', '  Test.Etudiant@Revisia.TN ', '$2b$12$hash', v_id);
    SELECT COUNT(*) INTO v_nb FROM UTILISATEUR
     WHERE ID = v_id AND EMAIL = 'test.etudiant@revisia.tn' AND ROLE = 'ETUDIANT';
    verifier(v_nb = 1, 'inscrire : e-mail en minuscules, rôle ETUDIANT');
    BEGIN
        pkg_compte.inscrire('Doublon', 'test.etudiant@revisia.tn', 'x', v_num);
        verifier(FALSE, 'inscrire devait refuser un e-mail déjà utilisé');
    EXCEPTION
        WHEN pkg_compte.e_email_utilise THEN
            verifier(TRUE, 'inscrire refuse un e-mail déjà utilisé (ORA-20040)');
    END;
    BEGIN
        pkg_compte.inscrire('X', 'pas-un-email', 'x', v_num);
        verifier(FALSE, 'inscrire devait refuser un e-mail invalide');
    EXCEPTION
        WHEN pkg_compte.e_parametre_invalide THEN
            verifier(TRUE, 'inscrire refuse un e-mail invalide (ORA-20041)');
    END;
    v_curseur := pkg_compte.trouver_par_email('AMINE@revisia.tn');
    FETCH v_curseur INTO v_num, v_titre, v_texte, v_hash, v_role;
    v_nb := v_curseur%ROWCOUNT;
    CLOSE v_curseur;
    verifier(v_nb = 1 AND v_num = 2, 'trouver_par_email : insensible à la casse');

    pkg_compte.creer_matiere(v_id, 'Algorithmique', '#15803d', v_num);
    SELECT COUNT(*) INTO v_nb FROM v_progression_matiere
     WHERE MATIERE_ID = v_num AND COULEUR = '#15803D' AND STATUT = 'NOUVELLE';
    verifier(v_nb = 1, 'creer_matiere : visible dans v_progression_matiere');
    BEGIN
        pkg_compte.supprimer_matiere(v_num, 2);
        verifier(FALSE, 'supprimer_matiere devait refuser la matière d''un autre');
    EXCEPTION
        WHEN pkg_compte.e_matiere_inconnue THEN
            verifier(TRUE, 'supprimer_matiere refuse la matière d''un autre utilisateur (ORA-20043)');
    END;
    pkg_compte.supprimer_matiere(v_num, v_id);
    SELECT COUNT(*) INTO v_nb FROM MATIERE WHERE ID = v_num;
    verifier(v_nb = 0, 'supprimer_matiere : supprimée par son propriétaire');

    ROLLBACK;
    SELECT COUNT(*) INTO v_nb FROM CHUNK WHERE EMBEDDING IS NOT NULL;
    verifier(v_nb = 0, 'ROLLBACK final : les données de test sont intactes');

    IF v_echecs > 0 THEN
        RAISE_APPLICATION_ERROR(-20098, v_echecs || ' test(s) en échec');
    END IF;
END;
/

PROMPT === Fin de 07_vues_recherche_securite.sql ===
