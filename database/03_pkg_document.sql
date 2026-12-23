-- =====================================================================
-- RevisIA - 03_pkg_document.sql
-- Package pkg_document : import d'un document et de ses passages.
-- À exécuter en REVISIA sur FREEPDB1, après 01 et 02. Relançable.
--
-- Codes d'erreur métier de ce package (le backend les convertit en
-- HTTP 400 avec le message) :
--   -20001  document inexistant
--   -20002  passages rejetés lors d'un ajout en masse
--   -20003  document sans passage (indexation impossible)
--   -20004  matière inexistante
--   -20005  paramètre invalide
--
-- Transactions : les procédures ne font pas de COMMIT. C'est l'appelant
-- (le backend) qui valide, ce qui permet d'enchaîner ajouter_document,
-- ajouter_chunks et marquer_indexe dans une seule transaction et de tout
-- annuler si l'une des étapes échoue.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200

CREATE OR REPLACE PACKAGE pkg_document AS

    -- Codes d'erreur, en constantes pour ne pas répéter les nombres
    c_err_document_inexistant  CONSTANT PLS_INTEGER := -20001;
    c_err_passages_rejetes     CONSTANT PLS_INTEGER := -20002;
    c_err_document_vide        CONSTANT PLS_INTEGER := -20003;
    c_err_matiere_inexistante  CONSTANT PLS_INTEGER := -20004;
    c_err_parametre_invalide   CONSTANT PLS_INTEGER := -20005;

    -- Exceptions nommées : un appelant PL/SQL peut écrire
    -- WHEN pkg_document.e_document_inexistant au lieu de tester SQLCODE
    e_document_inexistant  EXCEPTION;
    e_passages_rejetes     EXCEPTION;
    e_document_vide        EXCEPTION;
    e_matiere_inexistante  EXCEPTION;
    e_parametre_invalide   EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_document_inexistant, -20001);
    PRAGMA EXCEPTION_INIT(e_passages_rejetes,    -20002);
    PRAGMA EXCEPTION_INIT(e_document_vide,       -20003);
    PRAGMA EXCEPTION_INIT(e_matiere_inexistante, -20004);
    PRAGMA EXCEPTION_INIT(e_parametre_invalide,  -20005);

    -- Collections pour l'ajout en masse. Tableaux associatifs (INDEX BY)
    -- car c'est la forme que python-oracledb sait lier en mode thin.
    -- L'embedding est transmis en texte '[0.12,-0.03,...]' puis converti
    -- par TO_VECTOR : le mode thin ne lie pas de tableau de VECTOR.
    -- Les tableaux doivent être denses et indexés à partir de 1.
    TYPE t_tab_nombre IS TABLE OF NUMBER          INDEX BY PLS_INTEGER;
    TYPE t_tab_texte  IS TABLE OF VARCHAR2(32767) INDEX BY PLS_INTEGER;

    -- Crée un document au statut EN_ATTENTE et renvoie son ID
    PROCEDURE ajouter_document (
        p_matiere_id  IN  DOCUMENT.MATIERE_ID%TYPE,
        p_titre       IN  DOCUMENT.TITRE%TYPE,
        p_type        IN  DOCUMENT.TYPE_SOURCE%TYPE,
        p_nb_pages    IN  DOCUMENT.NB_PAGES%TYPE,
        p_id          OUT DOCUMENT.ID%TYPE);

    -- Ajoute en une fois les passages d'un document, à la suite des
    -- passages existants. Tout ou rien : si un passage est rejeté,
    -- aucun n'est enregistré et l'erreur liste les passages fautifs.
    PROCEDURE ajouter_chunks (
        p_document_id  IN  DOCUMENT.ID%TYPE,
        p_num_pages    IN  t_tab_nombre,
        p_contenus     IN  t_tab_texte,
        p_embeddings   IN  t_tab_texte,
        p_nb_ajoutes   OUT PLS_INTEGER);

    -- Passe le document à INDEXE (il doit avoir au moins un passage).
    -- p_nb_pages : nombre de pages connu après l'extraction (facultatif)
    PROCEDURE marquer_indexe (
        p_document_id  IN DOCUMENT.ID%TYPE,
        p_nb_pages     IN DOCUMENT.NB_PAGES%TYPE DEFAULT NULL);

    -- Passe le document à ERREUR (échec d'extraction côté backend)
    PROCEDURE marquer_erreur (p_document_id IN DOCUMENT.ID%TYPE);

    -- Supprime le document, ses passages, fiches et QCM (ON DELETE CASCADE)
    PROCEDURE supprimer_document (p_document_id IN DOCUMENT.ID%TYPE);

    -- Enregistre une fiche générée par l'IA. Le trigger trg_doc_statut_fiche
    -- refuse la fiche (ORA-20010) si le document n'est pas INDEXE.
    PROCEDURE enregistrer_fiche (
        p_document_id  IN  FICHE.DOCUMENT_ID%TYPE,
        p_titre        IN  FICHE.TITRE%TYPE,
        p_contenu      IN  FICHE.CONTENU%TYPE,
        p_id           OUT FICHE.ID%TYPE);

END pkg_document;
/

CREATE OR REPLACE PACKAGE BODY pkg_document AS

    -- -----------------------------------------------------------------
    -- Procédure privée (absente de la spécification) : vérifie que le
    -- document existe et verrouille sa ligne avec FOR UPDATE, pour
    -- qu'une autre session ne le supprime pas pendant l'opération.
    -- -----------------------------------------------------------------
    PROCEDURE verrouiller_document (p_document_id IN DOCUMENT.ID%TYPE) IS
        v_id DOCUMENT.ID%TYPE;
    BEGIN
        SELECT ID INTO v_id
          FROM DOCUMENT
         WHERE ID = p_document_id
           FOR UPDATE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(c_err_document_inexistant,
                'Document ' || p_document_id || ' inexistant');
    END verrouiller_document;

    -- -----------------------------------------------------------------
    PROCEDURE ajouter_document (
        p_matiere_id  IN  DOCUMENT.MATIERE_ID%TYPE,
        p_titre       IN  DOCUMENT.TITRE%TYPE,
        p_type        IN  DOCUMENT.TYPE_SOURCE%TYPE,
        p_nb_pages    IN  DOCUMENT.NB_PAGES%TYPE,
        p_id          OUT DOCUMENT.ID%TYPE)
    IS
        v_nb  PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v_nb FROM MATIERE WHERE ID = p_matiere_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_matiere_inexistante,
                'Matière ' || p_matiere_id || ' inexistante');
        END IF;

        -- message clair plutôt que l'ORA-02290 de la contrainte CHECK
        IF UPPER(p_type) NOT IN ('PDF', 'TXT', 'MD', 'NOTES') OR p_type IS NULL THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Type de source « ' || p_type || ' » invalide (PDF, TXT, MD ou NOTES)');
        END IF;

        INSERT INTO DOCUMENT (MATIERE_ID, TITRE, TYPE_SOURCE, NB_PAGES)
        VALUES (p_matiere_id, p_titre, UPPER(p_type), p_nb_pages)
        RETURNING ID INTO p_id;
    END ajouter_document;

    -- -----------------------------------------------------------------
    PROCEDURE ajouter_chunks (
        p_document_id  IN  DOCUMENT.ID%TYPE,
        p_num_pages    IN  t_tab_nombre,
        p_contenus     IN  t_tab_texte,
        p_embeddings   IN  t_tab_texte,
        p_nb_ajoutes   OUT PLS_INTEGER)
    IS
        v_ordre_base  CHUNK.ORDRE%TYPE;
        v_ordres      t_tab_nombre;
        v_nb_erreurs  PLS_INTEGER;
        v_detail      VARCHAR2(4000);
        -- ORA-24381 : levée à la fin d'un FORALL ... SAVE EXCEPTIONS
        -- si au moins une ligne a échoué
        e_erreurs_forall EXCEPTION;
        PRAGMA EXCEPTION_INIT(e_erreurs_forall, -24381);
    BEGIN
        p_nb_ajoutes := 0;
        IF p_contenus.COUNT = 0 THEN
            RETURN;
        END IF;

        IF p_num_pages.COUNT <> p_contenus.COUNT
           OR p_embeddings.COUNT <> p_contenus.COUNT THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Les tableaux pages, contenus et embeddings doivent avoir la même taille');
        END IF;
        IF p_contenus.FIRST <> 1 OR p_contenus.LAST <> p_contenus.COUNT THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Les tableaux doivent être indexés de 1 à n sans trou');
        END IF;

        verrouiller_document(p_document_id);

        -- les nouveaux passages se placent après ceux qui existent déjà
        SELECT NVL(MAX(ORDRE), 0) INTO v_ordre_base
          FROM CHUNK
         WHERE DOCUMENT_ID = p_document_id;

        -- Dans un FORALL, l'indice i ne peut servir qu'à lire une
        -- collection (PLS-00430 sur « v_ordre_base + i ») : les numéros
        -- d'ordre sont donc calculés à l'avance dans une collection.
        FOR i IN 1 .. p_contenus.COUNT LOOP
            v_ordres(i) := v_ordre_base + i;
        END LOOP;

        -- Point de reprise : SAVE EXCEPTIONS garde les lignes réussies,
        -- il faut donc pouvoir les annuler si une autre ligne a échoué
        SAVEPOINT sp_ajouter_chunks;

        -- FORALL envoie toutes les lignes au moteur SQL en un seul aller-
        -- retour (au lieu d'un INSERT par passage dans une boucle).
        -- SAVE EXCEPTIONS continue après une erreur et les mémorise
        -- toutes dans SQL%BULK_EXCEPTIONS : on peut alors signaler tous
        -- les passages fautifs, pas seulement le premier.
        FORALL i IN 1 .. p_contenus.COUNT SAVE EXCEPTIONS
            INSERT INTO CHUNK (DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU, EMBEDDING)
            VALUES (p_document_id,
                    p_num_pages(i),
                    v_ordres(i),
                    p_contenus(i),
                    TO_VECTOR(p_embeddings(i), 384, FLOAT32));

        p_nb_ajoutes := SQL%ROWCOUNT;

    EXCEPTION
        WHEN e_erreurs_forall THEN
            v_nb_erreurs := SQL%BULK_EXCEPTIONS.COUNT;
            -- Détail des 5 premières erreurs (ERROR_INDEX = numéro du
            -- passage). SQL%BULK_EXCEPTIONS ne garde que le code : SQLERRM
            -- en redonne le message type, sans le nom de la contrainte.
            FOR j IN 1 .. LEAST(v_nb_erreurs, 5) LOOP
                v_detail := v_detail || CHR(10) || '  passage '
                    || SQL%BULK_EXCEPTIONS(j).ERROR_INDEX || ' : '
                    || SQLERRM(-SQL%BULK_EXCEPTIONS(j).ERROR_CODE);
            END LOOP;
            -- tout ou rien : on annule aussi les passages valides du lot
            ROLLBACK TO sp_ajouter_chunks;
            p_nb_ajoutes := 0;
            RAISE_APPLICATION_ERROR(c_err_passages_rejetes,
                v_nb_erreurs || ' passage(s) rejeté(s) sur ' || p_contenus.COUNT
                || ', aucun n''a été enregistré :' || v_detail);
    END ajouter_chunks;

    -- -----------------------------------------------------------------
    PROCEDURE marquer_indexe (
        p_document_id  IN DOCUMENT.ID%TYPE,
        p_nb_pages     IN DOCUMENT.NB_PAGES%TYPE DEFAULT NULL)
    IS
        v_nb  PLS_INTEGER;
    BEGIN
        verrouiller_document(p_document_id);

        SELECT COUNT(*) INTO v_nb FROM CHUNK WHERE DOCUMENT_ID = p_document_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_document_vide,
                'Le document ' || p_document_id || ' n''a aucun passage : indexation impossible');
        END IF;

        UPDATE DOCUMENT
           SET STATUT   = 'INDEXE',
               NB_PAGES = NVL(p_nb_pages, NB_PAGES)
         WHERE ID = p_document_id;
    END marquer_indexe;

    -- -----------------------------------------------------------------
    PROCEDURE marquer_erreur (p_document_id IN DOCUMENT.ID%TYPE) IS
    BEGIN
        verrouiller_document(p_document_id);
        UPDATE DOCUMENT SET STATUT = 'ERREUR' WHERE ID = p_document_id;
    END marquer_erreur;

    -- -----------------------------------------------------------------
    PROCEDURE supprimer_document (p_document_id IN DOCUMENT.ID%TYPE) IS
    BEGIN
        -- Un seul ordre DELETE : grâce à l'atomicité des instructions,
        -- Oracle annule déjà toute la cascade si une ligne échoue, sans
        -- qu'un SAVEPOINT soit nécessaire.
        DELETE FROM DOCUMENT WHERE ID = p_document_id;
        IF SQL%ROWCOUNT = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_document_inexistant,
                'Document ' || p_document_id || ' inexistant');
        END IF;
    END supprimer_document;

    -- -----------------------------------------------------------------
    PROCEDURE enregistrer_fiche (
        p_document_id  IN  FICHE.DOCUMENT_ID%TYPE,
        p_titre        IN  FICHE.TITRE%TYPE,
        p_contenu      IN  FICHE.CONTENU%TYPE,
        p_id           OUT FICHE.ID%TYPE)
    IS
    BEGIN
        IF TRIM(p_titre) IS NULL OR p_contenu IS NULL OR DBMS_LOB.GETLENGTH(p_contenu) = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Une fiche doit avoir un titre et un contenu');
        END IF;
        verrouiller_document(p_document_id);
        INSERT INTO FICHE (DOCUMENT_ID, TITRE, CONTENU)
        VALUES (p_document_id, TRIM(p_titre), p_contenu)
        RETURNING ID INTO p_id;
    END enregistrer_fiche;

END pkg_document;
/

-- Arrête le script si le package ne compile pas : une erreur de
-- compilation n'est qu'un avertissement pour SQL*Plus et ne déclenche
-- pas WHENEVER SQLERROR.
SHOW ERRORS PACKAGE pkg_document
SHOW ERRORS PACKAGE BODY pkg_document
DECLARE
    v_nb PLS_INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM USER_ERRORS WHERE NAME = 'PKG_DOCUMENT';
    IF v_nb > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, 'pkg_document ne compile pas : ' || v_nb || ' erreur(s)');
    END IF;
END;
/

-- =====================================================================
-- Tests (bloc anonyme). Tout est annulé par le ROLLBACK final : les
-- données de test de 02_donnees_test.sql restent inchangées.
-- =====================================================================
PROMPT
PROMPT === Tests de pkg_document
DECLARE
    v_doc     DOCUMENT.ID%TYPE;
    v_nb      PLS_INTEGER;
    v_statut  DOCUMENT.STATUT%TYPE;
    v_vecteur VARCHAR2(32767);
    v_pages   pkg_document.t_tab_nombre;
    v_textes  pkg_document.t_tab_texte;
    v_embs    pkg_document.t_tab_texte;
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
    -- vecteur de 384 composantes au format texte attendu par TO_VECTOR
    FOR k IN 1 .. 384 LOOP
        v_vecteur := v_vecteur || CASE WHEN k > 1 THEN ',' END
            || TO_CHAR(ROUND(SIN(k), 4), 'FM9990D0000', 'NLS_NUMERIC_CHARACTERS=''.,''');
    END LOOP;
    v_vecteur := '[' || v_vecteur || ']';

    -- 1. création
    pkg_document.ajouter_document(1, 'Test : normalisation', 'pdf', 3, v_doc);
    SELECT STATUT INTO v_statut FROM DOCUMENT WHERE ID = v_doc;
    verifier(v_statut = 'EN_ATTENTE', 'ajouter_document crée le document ' || v_doc || ' au statut EN_ATTENTE');

    -- 2. indexation impossible sans passage
    BEGIN
        pkg_document.marquer_indexe(v_doc);
        verifier(FALSE, 'marquer_indexe devait refuser un document sans passage');
    EXCEPTION
        WHEN pkg_document.e_document_vide THEN
            verifier(TRUE, 'marquer_indexe refuse un document sans passage (ORA-20003)');
    END;

    -- 3. ajout en masse de 3 passages, dont un avec embedding
    v_pages(1) := 1; v_textes(1) := 'La 1FN impose des attributs atomiques.';           v_embs(1) := v_vecteur;
    v_pages(2) := 2; v_textes(2) := 'La 2FN interdit les dépendances partielles.';     v_embs(2) := NULL;
    v_pages(3) := 3; v_textes(3) := 'La 3FN interdit les dépendances transitives.';    v_embs(3) := NULL;
    pkg_document.ajouter_chunks(v_doc, v_pages, v_textes, v_embs, v_nb);
    verifier(v_nb = 3, 'ajouter_chunks insère 3 passages avec FORALL');
    SELECT VECTOR_DIMENSION_COUNT(EMBEDDING) INTO v_nb
      FROM CHUNK WHERE DOCUMENT_ID = v_doc AND ORDRE = 1;
    verifier(v_nb = 384, 'l''embedding texte est converti en VECTOR de 384 dimensions');

    -- 4. SAVE EXCEPTIONS : un lot de 3 passages dont 2 invalides
    v_pages(1) := 4; v_textes(1) := 'Passage valide.';
    v_pages(2) := 0; v_textes(2) := 'Page 0 : viole ck_chunk_page.';
    v_pages(3) := 5; v_textes(3) := NULL;   -- viole NOT NULL sur CONTENU
    v_embs(1) := NULL;
    BEGIN
        pkg_document.ajouter_chunks(v_doc, v_pages, v_textes, v_embs, v_nb);
        verifier(FALSE, 'ajouter_chunks devait rejeter le lot');
    EXCEPTION
        WHEN pkg_document.e_passages_rejetes THEN
            DBMS_OUTPUT.PUT_LINE('       message : ' || REPLACE(SQLERRM, CHR(10), CHR(10) || '       '));
            SELECT COUNT(*) INTO v_nb FROM CHUNK WHERE DOCUMENT_ID = v_doc;
            verifier(v_nb = 3, 'SAVE EXCEPTIONS signale les 2 erreurs et ROLLBACK TO annule aussi le passage valide');
    END;

    -- 5. tableaux de tailles différentes
    v_pages.DELETE(3);
    BEGIN
        pkg_document.ajouter_chunks(v_doc, v_pages, v_textes, v_embs, v_nb);
        verifier(FALSE, 'ajouter_chunks devait refuser des tableaux de tailles différentes');
    EXCEPTION
        WHEN pkg_document.e_parametre_invalide THEN
            verifier(TRUE, 'ajouter_chunks refuse des tableaux de tailles différentes (ORA-20005)');
    END;

    -- 6. indexation
    pkg_document.marquer_indexe(v_doc);
    SELECT STATUT INTO v_statut FROM DOCUMENT WHERE ID = v_doc;
    verifier(v_statut = 'INDEXE', 'marquer_indexe passe le document à INDEXE');

    -- 7. matière et document inexistants
    BEGIN
        pkg_document.ajouter_document(999, 'X', 'PDF', 1, v_doc);
        verifier(FALSE, 'ajouter_document devait refuser une matière inexistante');
    EXCEPTION
        WHEN pkg_document.e_matiere_inexistante THEN
            verifier(TRUE, 'ajouter_document refuse une matière inexistante (ORA-20004)');
    END;
    BEGIN
        pkg_document.marquer_indexe(-1);
        verifier(FALSE, 'marquer_indexe devait refuser un document inexistant');
    EXCEPTION
        WHEN pkg_document.e_document_inexistant THEN
            verifier(TRUE, 'marquer_indexe refuse un document inexistant (ORA-20001)');
    END;

    -- 7 bis. enregistrement d'une fiche sur un document indexé
    DECLARE
        v_fiche FICHE.ID%TYPE;
    BEGIN
        pkg_document.enregistrer_fiche(1, 'Fiche de test', 'Contenu [p. 1]', v_fiche);
        SELECT COUNT(*) INTO v_nb FROM FICHE WHERE ID = v_fiche AND DOCUMENT_ID = 1;
        verifier(v_nb = 1, 'enregistrer_fiche crée la fiche du document');
    END;
    BEGIN
        DECLARE
            v_fiche FICHE.ID%TYPE;
        BEGIN
            pkg_document.enregistrer_fiche(1, '  ', 'x', v_fiche);
            verifier(FALSE, 'enregistrer_fiche devait refuser un titre vide');
        END;
    EXCEPTION
        WHEN pkg_document.e_parametre_invalide THEN
            verifier(TRUE, 'enregistrer_fiche refuse un titre vide (ORA-20005)');
    END;

    -- 8. suppression en cascade d'un document des données de test
    --    (document 1 : 10 passages, 1 fiche, 1 QCM de 5 questions)
    pkg_document.supprimer_document(1);
    SELECT COUNT(*) INTO v_nb FROM CHUNK WHERE DOCUMENT_ID = 1;
    verifier(v_nb = 0, 'supprimer_document supprime aussi les passages');
    SELECT COUNT(*) INTO v_nb FROM QUESTION WHERE QCM_ID = 1;
    verifier(v_nb = 0, 'supprimer_document supprime aussi le QCM et ses questions');
    BEGIN
        pkg_document.supprimer_document(1);
        verifier(FALSE, 'supprimer_document devait signaler un document déjà supprimé');
    EXCEPTION
        WHEN pkg_document.e_document_inexistant THEN
            verifier(TRUE, 'supprimer_document signale un document inexistant (ORA-20001)');
    END;

    ROLLBACK;
    SELECT COUNT(*) INTO v_nb FROM CHUNK WHERE DOCUMENT_ID = 1;
    verifier(v_nb = 10, 'ROLLBACK final : les données de test sont intactes');

    IF v_echecs > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, v_echecs || ' test(s) en échec');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Tous les tests de pkg_document sont passés.');
END;
/
