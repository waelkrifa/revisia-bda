-- =====================================================================
-- RevisIA - 08_performance.sql
-- Mesures de performance, à lancer en REVISIA :
--   A. recherche vectorielle exacte / approchée, avec et sans idx_chunk_vec
--   B. v_progression_matiere avec et sans index sur les clés étrangères
--
-- Volume généré (identifiants à partir de 100001 pour les retrouver) :
--   100 étudiants, 200 matières, 1 000 documents, 20 000 passages avec
--   vecteurs de 384 dimensions regroupés par matière et par document,
--   2 000 QCM, 10 000 questions,
--   20 000 tentatives terminées, 10 000 cartes de révision.
--
-- Méthode : chaque requête est exécutée une fois à blanc (cache chaud),
-- puis N fois ; on retient le temps moyen en ms. Le plan de chaque
-- requête est affiché par EXPLAIN PLAN + DBMS_XPLAN, et une exécution
-- isolée est chronométrée par SET TIMING ON.
--
-- Le script se termine en supprimant toutes les données générées, en
-- recréant les index supprimés et en reconstruisant idx_chunk_vec. S'il
-- est interrompu, le relancer : le premier bloc remet la base en état.
-- Les ordres DDL (DROP/CREATE INDEX) valident la transaction en cours.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET VERIFY OFF
SET TAB OFF
SET LINESIZE 200
SET PAGESIZE 200

-- temps moyens mesurés (ms), affichés dans le tableau final
VARIABLE t_creation_index NUMBER
VARIABLE t_v_exacte       NUMBER
VARIABLE t_v_approchee    NUMBER
VARIABLE t_v_doc          NUMBER
VARIABLE t_v_sans_index   NUMBER
VARIABLE rappel_approx    NUMBER
VARIABLE t_p_un_avec      NUMBER
VARIABLE t_p_un_sans      NUMBER
VARIABLE t_p_tous_avec    NUMBER
VARIABLE t_p_tous_sans    NUMBER
VARIABLE t_cascade_avec   NUMBER
VARIABLE t_cascade_sans   NUMBER

-- ---------------------------------------------------------------------
-- 0. Remise en état (utile si une exécution précédente a été coupée)
-- ---------------------------------------------------------------------
PROMPT === 0. Remise en état
DECLARE
    TYPE t_ddl IS TABLE OF VARCHAR2(200) INDEX BY VARCHAR2(30);
    v_index t_ddl;
    v_nom   VARCHAR2(30);
    v_nb    PLS_INTEGER;
BEGIN
    -- index des clés étrangères utilisés par v_progression_matiere
    -- (mêmes définitions que 01_tables.sql)
    v_index('IDX_DOCUMENT_MATIERE') := 'CREATE INDEX idx_document_matiere ON DOCUMENT (MATIERE_ID)';
    v_index('IDX_QCM_DOCUMENT')     := 'CREATE INDEX idx_qcm_document ON QCM (DOCUMENT_ID)';
    v_index('IDX_QUESTION_QCM')     := 'CREATE INDEX idx_question_qcm ON QUESTION (QCM_ID)';
    v_index('IDX_TENTATIVE_QCM')    := 'CREATE INDEX idx_tentative_qcm ON TENTATIVE (QCM_ID)';
    v_index('IDX_CARTE_QUESTION')   := 'CREATE INDEX idx_carte_question ON CARTE_REVISION (QUESTION_ID)';
    v_nom := v_index.FIRST;
    WHILE v_nom IS NOT NULL LOOP
        SELECT COUNT(*) INTO v_nb FROM USER_INDEXES WHERE INDEX_NAME = v_nom;
        IF v_nb = 0 THEN
            EXECUTE IMMEDIATE v_index(v_nom);
            DBMS_OUTPUT.PUT_LINE('index recréé : ' || v_nom);
        END IF;
        v_nom := v_index.NEXT(v_nom);
    END LOOP;

    -- les triggers d'audit sont coupés pendant le chargement de masse
    EXECUTE IMMEDIATE 'ALTER TRIGGER trg_audit_document ENABLE';
    EXECUTE IMMEDIATE 'ALTER TRIGGER trg_audit_tentative ENABLE';

    SELECT COUNT(*) INTO v_nb FROM UTILISATEUR WHERE ID >= 100001;
    IF v_nb > 0 THEN
        EXECUTE IMMEDIATE 'ALTER TRIGGER trg_audit_document DISABLE';
        EXECUTE IMMEDIATE 'ALTER TRIGGER trg_audit_tentative DISABLE';
        DELETE FROM UTILISATEUR WHERE ID >= 100001;   -- cascade sur tout le reste
        COMMIT;
        EXECUTE IMMEDIATE 'ALTER TRIGGER trg_audit_document ENABLE';
        EXECUTE IMMEDIATE 'ALTER TRIGGER trg_audit_tentative ENABLE';
        DBMS_OUTPUT.PUT_LINE('données d''une exécution précédente supprimées');
    END IF;
    DBMS_OUTPUT.PUT_LINE('base prête');
END;
/

-- ---------------------------------------------------------------------
-- 1. Génération du volume de test
-- ---------------------------------------------------------------------
PROMPT === 1. Génération des données (patience : environ une minute)
ALTER TRIGGER trg_audit_document DISABLE;
ALTER TRIGGER trg_audit_tentative DISABLE;

SET TIMING ON
-- 100 étudiants, 2 matières chacun
INSERT INTO UTILISATEUR (ID, NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE)
SELECT 100000 + LEVEL, 'Étudiant perf ' || LEVEL, 'perf' || LEVEL || '@revisia.tn', 'non-utilisable', 'ETUDIANT'
  FROM DUAL CONNECT BY LEVEL <= 100;

INSERT INTO MATIERE (ID, UTILISATEUR_ID, NOM, COULEUR)
SELECT 100000 + LEVEL, 100000 + CEIL(LEVEL / 2), 'Matière perf ' || LEVEL, '#4F46E5'
  FROM DUAL CONNECT BY LEVEL <= 200;

-- 5 documents indexés par matière
INSERT INTO DOCUMENT (ID, MATIERE_ID, TITRE, TYPE_SOURCE, NB_PAGES, STATUT, DATE_IMPORT)
SELECT 100000 + LEVEL, 100000 + CEIL(LEVEL / 5), 'Document perf ' || LEVEL, 'PDF', 20, 'INDEXE',
       SYSTIMESTAMP - NUMTODSINTERVAL(MOD(LEVEL, 90), 'DAY')
  FROM DUAL CONNECT BY LEVEL <= 1000;

-- 2 QCM par document, 5 questions par QCM
INSERT INTO QCM (ID, DOCUMENT_ID, TITRE, NB_QUESTIONS, DIFFICULTE)
SELECT 100000 + LEVEL, 100000 + CEIL(LEVEL / 2), 'QCM perf ' || LEVEL, 5, 'MOYEN'
  FROM DUAL CONNECT BY LEVEL <= 2000;

INSERT INTO QUESTION (ID, QCM_ID, ENONCE)
SELECT 100000 + LEVEL, 100000 + CEIL(LEVEL / 5), 'Question perf ' || LEVEL
  FROM DUAL CONNECT BY LEVEL <= 10000;

-- 10 tentatives terminées par QCM, passées par le propriétaire du QCM
INSERT INTO TENTATIVE (ID, QCM_ID, UTILISATEUR_ID, DATE_DEBUT, SCORE, STATUT)
SELECT 100000 + g.N, q.ID, m.UTILISATEUR_ID,
       SYSTIMESTAMP - NUMTODSINTERVAL(MOD(g.N, 30), 'DAY'), MOD(g.N * 7, 101), 'TERMINEE'
  FROM (SELECT LEVEL AS N FROM DUAL CONNECT BY LEVEL <= 20000) g
  JOIN QCM q      ON q.ID = 100000 + CEIL(g.N / 10)
  JOIN DOCUMENT d ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID;

-- une carte par question pour son propriétaire, un tiers dues aujourd'hui
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, PROCHAINE_DATE)
SELECT qu.ID, m.UTILISATEUR_ID, qu.ID, TRUNC(SYSDATE) + MOD(qu.ID, 3) - 1
  FROM QUESTION qu
  JOIN QCM q      ON q.ID = qu.QCM_ID
  JOIN DOCUMENT d ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID
 WHERE qu.ID >= 100001;
SET TIMING OFF

-- 20 000 passages (20 par document) avec des vecteurs de 384 composantes
-- structurés comme de vrais embeddings : les passages d'un même cours se
-- ressemblent. vecteur = thème de la matière (écart-type 1)
--                      + particularité du document (0,5) + bruit (0,5).
-- Des vecteurs purement aléatoires n'ont aucun regroupement : l'index
-- IVF (partitions autour de centroïdes) y perd tout son sens.
-- Génération en PL/SQL par paquets de 1 000 lignes (FORALL)
PROMPT --- 20 000 passages avec vecteurs
DECLARE
    TYPE t_num   IS TABLE OF NUMBER        INDEX BY PLS_INTEGER;
    TYPE t_texte IS TABLE OF VARCHAR2(4000) INDEX BY PLS_INTEGER;
    v_id    t_num;
    v_doc   t_num;
    v_ordre t_num;
    v_contenu t_texte;
    v_vec   t_texte;
    v_txt   VARCHAR2(4000);
    v_theme t_num;            -- thème de la matière courante
    v_cours t_num;            -- thème + particularité du document courant
    v_n     PLS_INTEGER;
    v_debut TIMESTAMP := SYSTIMESTAMP;
BEGIN
    DBMS_RANDOM.SEED(2027);   -- mêmes vecteurs à chaque exécution
    FOR paquet IN 0 .. 19 LOOP
        FOR i IN 1 .. 1000 LOOP
            v_n := paquet * 1000 + i - 1;              -- 0 .. 19 999
            IF MOD(v_n, 100) = 0 THEN                  -- nouvelle matière (5 documents x 20)
                FOR d IN 1 .. 384 LOOP v_theme(d) := DBMS_RANDOM.NORMAL; END LOOP;
            END IF;
            IF MOD(v_n, 20) = 0 THEN                   -- nouveau document
                FOR d IN 1 .. 384 LOOP v_cours(d) := v_theme(d) + 0.5 * DBMS_RANDOM.NORMAL; END LOOP;
            END IF;
            v_id(i)      := 1000000 + paquet * 1000 + i;
            v_contenu(i) := 'Passage de performance ' || (paquet * 1000 + i);
            v_doc(i)   := 100001 + TRUNC((paquet * 1000 + i - 1) / 20);
            v_ordre(i) := MOD(paquet * 1000 + i - 1, 20) + 1;
            v_txt := '[';
            FOR d IN 1 .. 384 LOOP
                v_txt := v_txt || CASE WHEN d > 1 THEN ',' END
                         || TO_CHAR(ROUND(v_cours(d) + 0.5 * DBMS_RANDOM.NORMAL, 4), 'FM990.0000');
            END LOOP;
            v_vec(i) := v_txt || ']';
        END LOOP;
        FORALL i IN 1 .. 1000
            INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU, EMBEDDING)
            VALUES (v_id(i), v_doc(i), v_ordre(i), v_ordre(i), v_contenu(i),
                    TO_VECTOR(v_vec(i), 384, FLOAT32));
    END LOOP;
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('20 000 passages insérés en '
        || ROUND(EXTRACT(MINUTE FROM SYSTIMESTAMP - v_debut) * 60
                 + EXTRACT(SECOND FROM SYSTIMESTAMP - v_debut), 1) || ' s');
END;
/

ALTER TRIGGER trg_audit_document ENABLE;
ALTER TRIGGER trg_audit_tentative ENABLE;

BEGIN
    FOR t IN (SELECT TABLE_NAME FROM USER_TABLES
               WHERE TABLE_NAME IN ('UTILISATEUR', 'MATIERE', 'DOCUMENT', 'CHUNK', 'QCM',
                                    'QUESTION', 'TENTATIVE', 'CARTE_REVISION')) LOOP
        DBMS_STATS.GATHER_TABLE_STATS(USER, t.TABLE_NAME, cascade => TRUE);
    END LOOP;
END;
/

SELECT 'CHUNK' AS TABLE_NOM, COUNT(*) AS NB_LIGNES FROM CHUNK
UNION ALL SELECT 'DOCUMENT', COUNT(*) FROM DOCUMENT
UNION ALL SELECT 'QCM', COUNT(*) FROM QCM
UNION ALL SELECT 'QUESTION', COUNT(*) FROM QUESTION
UNION ALL SELECT 'TENTATIVE', COUNT(*) FROM TENTATIVE
UNION ALL SELECT 'CARTE_REVISION', COUNT(*) FROM CARTE_REVISION;

-- ---------------------------------------------------------------------
-- A. Recherche vectorielle
--    Vecteur de requête : celui du passage 1000001 (premier passage de
--    test), recherche des 5 plus proches voisins en distance cosinus.
-- ---------------------------------------------------------------------
PROMPT
PROMPT === A. Recherche vectorielle sur 20 000 passages

-- l'index IVF créé à l'installation ne connaissait que quelques dizaines
-- de vecteurs : on le reconstruit pour que ses partitions (centroïdes)
-- représentent les 20 000 vecteurs, comme le fait 10_reconstruire_index_vectoriel.sql
DECLARE
    v_debut TIMESTAMP := SYSTIMESTAMP;
BEGIN
    EXECUTE IMMEDIATE 'DROP INDEX IF EXISTS idx_chunk_vec';
    EXECUTE IMMEDIATE 'CREATE VECTOR INDEX idx_chunk_vec ON CHUNK (EMBEDDING) '
                   || 'ORGANIZATION NEIGHBOR PARTITIONS DISTANCE COSINE WITH TARGET ACCURACY 95';
    :t_creation_index := ROUND((EXTRACT(MINUTE FROM SYSTIMESTAMP - v_debut) * 60
                               + EXTRACT(SECOND FROM SYSTIMESTAMP - v_debut)) * 1000);
    DBMS_OUTPUT.PUT_LINE('idx_chunk_vec reconstruit sur 20 000 vecteurs en ' || :t_creation_index || ' ms');
END;
/

-- Remarque : sous Oracle 23.26, un FETCH FIRST sans mot-clé passe déjà
-- par l'index IVF (même plan que A2). Seul FETCH EXACT garantit la
-- recherche exacte : c'est ce que fait pkg_recherche en mode EXACTE.
PROMPT --- Plan A0 : FETCH FIRST sans mot-clé (l'optimiseur choisit l'index)
EXPLAIN PLAN FOR
SELECT ID FROM CHUNK
 ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
 FETCH FIRST 5 ROWS ONLY;
SELECT PLAN_TABLE_OUTPUT FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC ROWS'));

PROMPT --- Plan A1 : recherche exacte FETCH EXACT (parcours complet + tri)
EXPLAIN PLAN FOR
SELECT ID FROM CHUNK
 ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
 FETCH EXACT FIRST 5 ROWS ONLY;
SELECT PLAN_TABLE_OUTPUT FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC ROWS'));

PROMPT --- Plan A2 : recherche approchée (index IVF idx_chunk_vec)
EXPLAIN PLAN FOR
SELECT ID FROM CHUNK
 ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
 FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90;
SELECT PLAN_TABLE_OUTPUT FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC ROWS'));

PROMPT --- Plan A3 : recherche exacte limitée à un document (cas réel de RevisIA)
EXPLAIN PLAN FOR
SELECT ID FROM CHUNK
 WHERE DOCUMENT_ID = 100500
 ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
 FETCH EXACT FIRST 5 ROWS ONLY;
SELECT PLAN_TABLE_OUTPUT FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC ROWS'));

PROMPT --- Exécutions isolées (SET TIMING ON) : exacte, approchée, limitée à un document
SET TIMING ON
SELECT COUNT(*) AS NB FROM (
    SELECT ID FROM CHUNK
     ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
     FETCH EXACT FIRST 5 ROWS ONLY);
SELECT COUNT(*) AS NB FROM (
    SELECT ID FROM CHUNK
     ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
     FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90);
SELECT COUNT(*) AS NB FROM (
    SELECT ID FROM CHUNK
     WHERE DOCUMENT_ID = 100500
     ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
     FETCH EXACT FIRST 5 ROWS ONLY);
SET TIMING OFF

-- temps moyens sur N exécutions, et rappel de la recherche approchée :
-- part des 10 vrais plus proches voisins retrouvés par l'index, moyennée
-- sur 20 vecteurs de requête différents
DECLARE
    c_n      CONSTANT PLS_INTEGER := 20;
    TYPE t_ids IS TABLE OF NUMBER;
    v_ids    t_ids;
    v_exact  t_ids;
    v_q      VECTOR(384, FLOAT32);
    v_debut  TIMESTAMP;
    v_communs PLS_INTEGER := 0;

    FUNCTION ms_depuis (p_debut TIMESTAMP) RETURN NUMBER IS
        v_d INTERVAL DAY TO SECOND := SYSTIMESTAMP - p_debut;
    BEGIN
        RETURN (EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000;
    END ms_depuis;
BEGIN
    SELECT EMBEDDING INTO v_q FROM CHUNK WHERE ID = 1000001;

    -- exécution à blanc de chaque requête (cache chaud)
    SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
     ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH EXACT FIRST 5 ROWS ONLY;
    SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
     ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90;

    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
         ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH EXACT FIRST 5 ROWS ONLY;
    END LOOP;
    :t_v_exacte := ROUND(ms_depuis(v_debut) / c_n, 1);

    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
         ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90;
    END LOOP;
    :t_v_approchee := ROUND(ms_depuis(v_debut) / c_n, 1);

    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
         WHERE DOCUMENT_ID = 100500
         ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH EXACT FIRST 5 ROWS ONLY;
    END LOOP;
    :t_v_doc := ROUND(ms_depuis(v_debut) / c_n, 1);

    -- rappel@10 sur 20 requêtes
    FOR r IN 1 .. 20 LOOP
        SELECT EMBEDDING INTO v_q FROM CHUNK WHERE ID = 1000000 + r * 997;
        SELECT ID BULK COLLECT INTO v_exact FROM CHUNK
         ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH EXACT FIRST 10 ROWS ONLY;
        SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
         ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH APPROX FIRST 10 ROWS ONLY WITH TARGET ACCURACY 90;
        v_communs := v_communs + CARDINALITY(v_exact MULTISET INTERSECT v_ids);
    END LOOP;
    :rappel_approx := ROUND(100 * v_communs / 200, 1);

    DBMS_OUTPUT.PUT_LINE('A1 exacte              : ' || :t_v_exacte || ' ms');
    DBMS_OUTPUT.PUT_LINE('A2 approchée (index)   : ' || :t_v_approchee || ' ms, rappel@10 = ' || :rappel_approx || ' %');
    DBMS_OUTPUT.PUT_LINE('A3 exacte, 1 document  : ' || :t_v_doc || ' ms');
END;
/

PROMPT --- A4 : recherche approchée SANS idx_chunk_vec
DROP INDEX idx_chunk_vec;

EXPLAIN PLAN FOR
SELECT ID FROM CHUNK
 ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
 FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90;
SELECT PLAN_TABLE_OUTPUT FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC ROWS'));

SET TIMING ON
SELECT COUNT(*) AS NB FROM (
    SELECT ID FROM CHUNK
     ORDER BY VECTOR_DISTANCE(EMBEDDING, (SELECT EMBEDDING FROM CHUNK WHERE ID = 1000001), COSINE)
     FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90);
SET TIMING OFF

DECLARE
    c_n      CONSTANT PLS_INTEGER := 20;
    TYPE t_ids IS TABLE OF NUMBER;
    v_ids    t_ids;
    v_q      VECTOR(384, FLOAT32);
    v_debut  TIMESTAMP;
    v_d      INTERVAL DAY TO SECOND;
BEGIN
    SELECT EMBEDDING INTO v_q FROM CHUNK WHERE ID = 1000001;
    SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
     ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90;
    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT ID BULK COLLECT INTO v_ids FROM CHUNK
         ORDER BY VECTOR_DISTANCE(EMBEDDING, v_q, COSINE) FETCH APPROX FIRST 5 ROWS ONLY WITH TARGET ACCURACY 90;
    END LOOP;
    v_d := SYSTIMESTAMP - v_debut;
    :t_v_sans_index := ROUND((EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000 / c_n, 1);
    DBMS_OUTPUT.PUT_LINE('A4 approchée sans index : ' || :t_v_sans_index || ' ms');
END;
/

-- ---------------------------------------------------------------------
-- B. v_progression_matiere avec et sans index sur les clés étrangères
--    B1 : progression d'un étudiant (requête de l'écran Matières)
--    B2 : toute la vue (200 matières de test + matières de démo)
-- ---------------------------------------------------------------------
PROMPT
PROMPT === B. v_progression_matiere avec les index des clés étrangères

PROMPT --- Plan B1 avec index
EXPLAIN PLAN FOR SELECT * FROM v_progression_matiere WHERE UTILISATEUR_ID = 100050;
SELECT PLAN_TABLE_OUTPUT FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC ROWS'));

SET TIMING ON
SELECT COUNT(*) AS NB FROM v_progression_matiere WHERE UTILISATEUR_ID = 100050;
SELECT COUNT(*) AS NB FROM v_progression_matiere;
SET TIMING OFF

DECLARE
    c_n      CONSTANT PLS_INTEGER := 50;
    v_nb     PLS_INTEGER;
    v_debut  TIMESTAMP;
    v_d      INTERVAL DAY TO SECOND;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere WHERE UTILISATEUR_ID = 100050);
    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere WHERE UTILISATEUR_ID = 100000 + MOD(i, 100) + 1);
    END LOOP;
    v_d := SYSTIMESTAMP - v_debut;
    :t_p_un_avec := ROUND((EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000 / c_n, 2);

    SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere);
    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere);
    END LOOP;
    v_d := SYSTIMESTAMP - v_debut;
    :t_p_tous_avec := ROUND((EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000 / c_n, 2);
    DBMS_OUTPUT.PUT_LINE('B1 un étudiant, avec index : ' || :t_p_un_avec || ' ms');
    DBMS_OUTPUT.PUT_LINE('B2 toute la vue, avec index : ' || :t_p_tous_avec || ' ms');

    -- B3 : suppression d'une matière et de tout ce qui en dépend (5
    -- documents, 100 passages, 10 QCM, 50 questions, 100 tentatives, 50
    -- cartes) par ON DELETE CASCADE, annulée aussitôt (ROLLBACK)
    DELETE FROM MATIERE WHERE ID = 100200;
    ROLLBACK;
    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. 10 LOOP
        DELETE FROM MATIERE WHERE ID = 100000 + i * 10;
        ROLLBACK;
    END LOOP;
    v_d := SYSTIMESTAMP - v_debut;
    :t_cascade_avec := ROUND((EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000 / 10, 2);
    DBMS_OUTPUT.PUT_LINE('B3 suppression en cascade, avec index : ' || :t_cascade_avec || ' ms');
END;
/

PROMPT
PROMPT === B. v_progression_matiere SANS les index des clés étrangères
DROP INDEX idx_document_matiere;
DROP INDEX idx_qcm_document;
DROP INDEX idx_question_qcm;
DROP INDEX idx_tentative_qcm;
DROP INDEX idx_carte_question;
BEGIN
    FOR t IN (SELECT TABLE_NAME FROM USER_TABLES
               WHERE TABLE_NAME IN ('DOCUMENT', 'QCM', 'QUESTION', 'TENTATIVE', 'CARTE_REVISION')) LOOP
        DBMS_STATS.GATHER_TABLE_STATS(USER, t.TABLE_NAME, cascade => TRUE);
    END LOOP;
END;
/

PROMPT --- Plan B1 sans index
EXPLAIN PLAN FOR SELECT * FROM v_progression_matiere WHERE UTILISATEUR_ID = 100050;
SELECT PLAN_TABLE_OUTPUT FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC ROWS'));

SET TIMING ON
SELECT COUNT(*) AS NB FROM v_progression_matiere WHERE UTILISATEUR_ID = 100050;
SELECT COUNT(*) AS NB FROM v_progression_matiere;
SET TIMING OFF

DECLARE
    c_n      CONSTANT PLS_INTEGER := 50;
    v_nb     PLS_INTEGER;
    v_debut  TIMESTAMP;
    v_d      INTERVAL DAY TO SECOND;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere WHERE UTILISATEUR_ID = 100050);
    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere WHERE UTILISATEUR_ID = 100000 + MOD(i, 100) + 1);
    END LOOP;
    v_d := SYSTIMESTAMP - v_debut;
    :t_p_un_sans := ROUND((EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000 / c_n, 2);

    SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere);
    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. c_n LOOP
        SELECT COUNT(*) INTO v_nb FROM (SELECT * FROM v_progression_matiere);
    END LOOP;
    v_d := SYSTIMESTAMP - v_debut;
    :t_p_tous_sans := ROUND((EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000 / c_n, 2);
    DBMS_OUTPUT.PUT_LINE('B1 un étudiant, sans index : ' || :t_p_un_sans || ' ms');
    DBMS_OUTPUT.PUT_LINE('B2 toute la vue, sans index : ' || :t_p_tous_sans || ' ms');

    -- B3 : suppression d'une matière et de tout ce qui en dépend (5
    -- documents, 100 passages, 10 QCM, 50 questions, 100 tentatives, 50
    -- cartes) par ON DELETE CASCADE, annulée aussitôt (ROLLBACK)
    DELETE FROM MATIERE WHERE ID = 100200;
    ROLLBACK;
    v_debut := SYSTIMESTAMP;
    FOR i IN 1 .. 10 LOOP
        DELETE FROM MATIERE WHERE ID = 100000 + i * 10;
        ROLLBACK;
    END LOOP;
    v_d := SYSTIMESTAMP - v_debut;
    :t_cascade_sans := ROUND((EXTRACT(MINUTE FROM v_d) * 60 + EXTRACT(SECOND FROM v_d)) * 1000 / 10, 2);
    DBMS_OUTPUT.PUT_LINE('B3 suppression en cascade, sans index : ' || :t_cascade_sans || ' ms');
END;
/

-- ---------------------------------------------------------------------
-- 3. Nettoyage : suppression des données générées, index recréés,
--    index vectoriel reconstruit sur les vrais passages
-- ---------------------------------------------------------------------
PROMPT
PROMPT === Nettoyage
CREATE INDEX idx_document_matiere ON DOCUMENT (MATIERE_ID);
CREATE INDEX idx_qcm_document     ON QCM (DOCUMENT_ID);
CREATE INDEX idx_question_qcm     ON QUESTION (QCM_ID);
CREATE INDEX idx_tentative_qcm    ON TENTATIVE (QCM_ID);
CREATE INDEX idx_carte_question   ON CARTE_REVISION (QUESTION_ID);

ALTER TRIGGER trg_audit_document DISABLE;
ALTER TRIGGER trg_audit_tentative DISABLE;
DELETE FROM UTILISATEUR WHERE ID >= 100001;
COMMIT;
ALTER TRIGGER trg_audit_document ENABLE;
ALTER TRIGGER trg_audit_tentative ENABLE;

CREATE VECTOR INDEX idx_chunk_vec ON CHUNK (EMBEDDING)
    ORGANIZATION NEIGHBOR PARTITIONS
    DISTANCE COSINE
    WITH TARGET ACCURACY 95;

BEGIN
    FOR t IN (SELECT TABLE_NAME FROM USER_TABLES
               WHERE TABLE_NAME IN ('UTILISATEUR', 'MATIERE', 'DOCUMENT', 'CHUNK', 'QCM',
                                    'QUESTION', 'TENTATIVE', 'CARTE_REVISION')) LOOP
        DBMS_STATS.GATHER_TABLE_STATS(USER, t.TABLE_NAME, cascade => TRUE);
    END LOOP;
END;
/

-- ---------------------------------------------------------------------
-- 4. Tableau des temps mesurés
-- ---------------------------------------------------------------------
DECLARE
    v_nb       PLS_INTEGER;
    v_invalide PLS_INTEGER;

    PROCEDURE ligne (p_cas VARCHAR2, p_ms NUMBER) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(RPAD(p_cas, 58) || LPAD(TO_CHAR(p_ms, 'FM99990.00'), 10) || ' ms');
    END ligne;
BEGIN
    DBMS_OUTPUT.PUT_LINE(CHR(10) || '==================== Tableau des temps moyens ====================');
    ligne('Création de idx_chunk_vec (IVF, 20 000 vecteurs)', :t_creation_index);
    ligne('A1 recherche exacte, 20 000 passages', :t_v_exacte);
    ligne('A2 recherche approchée avec idx_chunk_vec', :t_v_approchee);
    ligne('A3 recherche exacte limitée à un document (20 passages)', :t_v_doc);
    ligne('A4 recherche approchée sans idx_chunk_vec', :t_v_sans_index);
    DBMS_OUTPUT.PUT_LINE(RPAD('Rappel@10 de la recherche approchée', 58) || LPAD(TO_CHAR(:rappel_approx, 'FM990.0'), 10) || ' %');
    ligne('B1 v_progression_matiere, un étudiant, avec index FK', :t_p_un_avec);
    ligne('B1 v_progression_matiere, un étudiant, sans index FK', :t_p_un_sans);
    ligne('B2 v_progression_matiere, toute la vue, avec index FK', :t_p_tous_avec);
    ligne('B2 v_progression_matiere, toute la vue, sans index FK', :t_p_tous_sans);
    ligne('B3 suppression en cascade d''une matière, avec index FK', :t_cascade_avec);
    ligne('B3 suppression en cascade d''une matière, sans index FK', :t_cascade_sans);

    SELECT COUNT(*) INTO v_nb FROM UTILISATEUR WHERE ID >= 100001;
    SELECT COUNT(*) INTO v_invalide FROM USER_OBJECTS
     WHERE STATUS <> 'VALID' AND OBJECT_TYPE <> 'MATERIALIZED VIEW';
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'Nettoyage : ' || v_nb || ' utilisateur de test restant, '
                         || v_invalide || ' objet invalide');
    IF v_nb > 0 OR v_invalide > 0 THEN
        RAISE_APPLICATION_ERROR(-20099, 'Nettoyage incomplet');
    END IF;
END;
/
