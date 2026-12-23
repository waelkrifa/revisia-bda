-- =====================================================================
-- RevisIA - 06_triggers.sql
-- Triggers : correction automatique des réponses, score des tentatives
-- (trigger composé), contrôle du statut des documents et audit.
-- À exécuter en REVISIA sur FREEPDB1, après 05. Relançable.
-- Tests : database/tests/test_triggers.sql
--
-- Codes d'erreur levés par les triggers :
--   -20010  génération refusée : le document n'est pas au statut INDEXE
--   -20011  le choix n'appartient pas à la question
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200

-- ---------------------------------------------------------------------
-- 1. trg_reponse_correction
--    Remplit REPONSE.EST_JUSTE à partir de CHOIX.EST_CORRECT. La règle
--    est garantie pour toute insertion, qu'elle vienne de pkg_qcm, d'un
--    script ou de SQL Developer : une valeur fournie est écrasée.
--    Lire CHOIX dans un trigger de ligne sur REPONSE est permis : la
--    table mutante est REPONSE, pas CHOIX.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_reponse_correction
BEFORE INSERT OR UPDATE OF CHOIX_ID ON REPONSE
FOR EACH ROW
BEGIN
    SELECT EST_CORRECT
      INTO :NEW.EST_JUSTE
      FROM CHOIX
     WHERE ID = :NEW.CHOIX_ID
       AND QUESTION_ID = :NEW.QUESTION_ID;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20011,
            'Le choix ' || :NEW.CHOIX_ID || ' n''appartient pas à la question ' || :NEW.QUESTION_ID);
END trg_reponse_correction;
/

-- ---------------------------------------------------------------------
-- 2. trg_tentative_score : trigger COMPOSÉ
--    Recalcule TENTATIVE.SCORE (pourcentage de bonnes réponses sur toutes
--    les questions du QCM) dès qu'une réponse est ajoutée ou modifiée.
--
--    Pourquoi un trigger de ligne simple échouerait :
--    le score se calcule en lisant REPONSE (SUM(EST_JUSTE)). Or, dans un
--    trigger FOR EACH ROW sur REPONSE, la table REPONSE est « mutante » :
--    l'instruction qui la modifie n'est pas terminée, et Oracle interdit
--    de la lire pour ne pas renvoyer un état à moitié modifié.
--    L'insertion lève alors ORA-04091 : table REVISIA.REPONSE is
--    mutating, trigger/function may not see it. Sous Oracle 23ai, c'est
--    le cas dès un INSERT ... VALUES d'une seule ligne comme pour un
--    INSERT ... SELECT de plusieurs lignes (démonstration dans
--    tests/test_triggers.sql, partie 5).
--
--    Solution : un trigger composé partage des variables entre ses
--    sections pendant une instruction.
--    - AFTER EACH ROW : on ne lit pas REPONSE, on note seulement
--      l'identifiant de la tentative touchée.
--    - AFTER STATEMENT : l'instruction est terminée, REPONSE n'est plus
--      mutante, on peut la lire et recalculer chaque score une seule fois.
--    Bonus : pour 5 réponses insérées en une instruction, le score est
--    recalculé 1 fois au lieu de 5.
--
--    Les suppressions de réponses ne sont pas suivies : elles n'arrivent
--    que par la cascade d'une suppression de tentative ou de QCM, et
--    mettre à jour TENTATIVE pendant sa propre suppression lèverait
--    justement ORA-04091 sur TENTATIVE.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_tentative_score
FOR INSERT OR UPDATE OF CHOIX_ID, EST_JUSTE ON REPONSE
COMPOUND TRIGGER

    -- ensemble des tentatives touchées : la clé est l'ID de la tentative,
    -- ce qui élimine les doublons sans recherche
    TYPE t_ensemble IS TABLE OF BOOLEAN INDEX BY PLS_INTEGER;
    v_tentatives t_ensemble;

    AFTER EACH ROW IS
    BEGIN
        v_tentatives(:NEW.TENTATIVE_ID) := TRUE;
    END AFTER EACH ROW;

    AFTER STATEMENT IS
        v_id PLS_INTEGER := v_tentatives.FIRST;
    BEGIN
        WHILE v_id IS NOT NULL LOOP
            -- deux sous-requêtes scalaires séparées : réunir SUM et le
            -- COUNT corrélé dans un même SELECT lèverait ORA-00937
            UPDATE TENTATIVE t
               SET t.SCORE = ROUND(100
                       * (SELECT NVL(SUM(r.EST_JUSTE), 0) FROM REPONSE r WHERE r.TENTATIVE_ID = t.ID)
                       / (SELECT COUNT(*) FROM QUESTION q WHERE q.QCM_ID = t.QCM_ID), 2)
             WHERE t.ID = v_id;
            v_id := v_tentatives.NEXT(v_id);
        END LOOP;
        -- les variables d'un trigger composé sont réinitialisées à chaque
        -- instruction : le vidage est une précaution de lisibilité
        v_tentatives.DELETE;
    END AFTER STATEMENT;

END trg_tentative_score;
/

-- ---------------------------------------------------------------------
-- 3. trg_doc_statut_qcm et trg_doc_statut_fiche
--    Refusent de générer un QCM ou une fiche tant que le document n'est
--    pas INDEXE : sans passages ni vecteurs, le LLM n'aurait aucune source
--    à citer. Un trigger ne porte que sur une table, d'où deux triggers.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_doc_statut_qcm
BEFORE INSERT ON QCM
FOR EACH ROW
DECLARE
    v_statut DOCUMENT.STATUT%TYPE;
BEGIN
    SELECT STATUT INTO v_statut FROM DOCUMENT WHERE ID = :NEW.DOCUMENT_ID;
    IF v_statut <> 'INDEXE' THEN
        RAISE_APPLICATION_ERROR(-20010,
            'Génération du QCM refusée : le document ' || :NEW.DOCUMENT_ID
            || ' est au statut ' || v_statut || ' (INDEXE attendu)');
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        NULL;   -- document inexistant : la clé étrangère fk_qcm_document le signalera
END trg_doc_statut_qcm;
/

CREATE OR REPLACE TRIGGER trg_doc_statut_fiche
BEFORE INSERT ON FICHE
FOR EACH ROW
DECLARE
    v_statut DOCUMENT.STATUT%TYPE;
BEGIN
    SELECT STATUT INTO v_statut FROM DOCUMENT WHERE ID = :NEW.DOCUMENT_ID;
    IF v_statut <> 'INDEXE' THEN
        RAISE_APPLICATION_ERROR(-20010,
            'Génération de la fiche refusée : le document ' || :NEW.DOCUMENT_ID
            || ' est au statut ' || v_statut || ' (INDEXE attendu)');
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        NULL;   -- document inexistant : la clé étrangère fk_fiche_document le signalera
END trg_doc_statut_fiche;
/

-- ---------------------------------------------------------------------
-- 4. Audit : trg_audit_document et trg_audit_tentative
--    Une ligne de JOURNAL_AUDIT par ligne modifiée. UTILISATEUR reçoit
--    l'utilisateur Oracle de la session (SESSION_USER : REVISIA, ou
--    REVISIA_APP pour le backend). Si le backend a renseigné l'étudiant
--    connecté avec DBMS_SESSION.SET_IDENTIFIER, il est ajouté aux détails.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_audit_document
AFTER INSERT OR UPDATE OR DELETE ON DOCUMENT
FOR EACH ROW
DECLARE
    v_operation  JOURNAL_AUDIT.OPERATION%TYPE;
    v_details    VARCHAR2(4000);
BEGIN
    IF INSERTING THEN
        v_operation := 'INSERT';
        v_details := 'ID=' || :NEW.ID || ', TITRE=' || :NEW.TITRE
                  || ', MATIERE_ID=' || :NEW.MATIERE_ID || ', STATUT=' || :NEW.STATUT;
    ELSIF UPDATING THEN
        v_operation := 'UPDATE';
        v_details := 'ID=' || :NEW.ID;
        IF UPDATING('STATUT') THEN
            v_details := v_details || ', STATUT ' || :OLD.STATUT || ' -> ' || :NEW.STATUT;
        END IF;
        IF UPDATING('TITRE') THEN
            v_details := v_details || ', TITRE « ' || :OLD.TITRE || ' » -> « ' || :NEW.TITRE || ' »';
        END IF;
    ELSIF DELETING THEN
        v_operation := 'DELETE';
        v_details := 'ID=' || :OLD.ID || ', TITRE=' || :OLD.TITRE;
    END IF;

    IF SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') IS NOT NULL THEN
        v_details := '[' || SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') || '] ' || v_details;
    END IF;

    INSERT INTO JOURNAL_AUDIT (TABLE_NOM, OPERATION, UTILISATEUR, DETAILS)
    VALUES ('DOCUMENT', v_operation, SYS_CONTEXT('USERENV', 'SESSION_USER'), SUBSTR(v_details, 1, 4000));
END trg_audit_document;
/

-- Sur TENTATIVE, seul le changement de STATUT est audité en UPDATE :
-- le score provisoire change à chaque réponse (trg_tentative_score) et
-- noierait le journal. La clôture, elle, enregistre le score final.
CREATE OR REPLACE TRIGGER trg_audit_tentative
AFTER INSERT OR DELETE OR UPDATE OF STATUT ON TENTATIVE
FOR EACH ROW
DECLARE
    v_operation  JOURNAL_AUDIT.OPERATION%TYPE;
    v_details    VARCHAR2(4000);
BEGIN
    IF INSERTING THEN
        v_operation := 'INSERT';
        v_details := 'ID=' || :NEW.ID || ', QCM_ID=' || :NEW.QCM_ID
                  || ', UTILISATEUR_ID=' || :NEW.UTILISATEUR_ID || ', STATUT=' || :NEW.STATUT;
    ELSIF UPDATING THEN
        v_operation := 'UPDATE';
        v_details := 'ID=' || :NEW.ID || ', STATUT ' || :OLD.STATUT || ' -> ' || :NEW.STATUT
                  || ', SCORE=' || :NEW.SCORE;
    ELSIF DELETING THEN
        v_operation := 'DELETE';
        v_details := 'ID=' || :OLD.ID || ', QCM_ID=' || :OLD.QCM_ID
                  || ', UTILISATEUR_ID=' || :OLD.UTILISATEUR_ID || ', SCORE=' || :OLD.SCORE;
    END IF;

    IF SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') IS NOT NULL THEN
        v_details := '[' || SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') || '] ' || v_details;
    END IF;

    INSERT INTO JOURNAL_AUDIT (TABLE_NOM, OPERATION, UTILISATEUR, DETAILS)
    VALUES ('TENTATIVE', v_operation, SYS_CONTEXT('USERENV', 'SESSION_USER'), SUBSTR(v_details, 1, 4000));
END trg_audit_tentative;
/

-- ---------------------------------------------------------------------
-- Contrôle : les 6 triggers existent, sont valides et activés
-- ---------------------------------------------------------------------
DECLARE
    v_liste VARCHAR2(4000);
    v_nb    PLS_INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_nb
      FROM USER_TRIGGERS t
      JOIN USER_OBJECTS o ON o.OBJECT_NAME = t.TRIGGER_NAME AND o.OBJECT_TYPE = 'TRIGGER'
     WHERE t.TRIGGER_NAME IN ('TRG_REPONSE_CORRECTION', 'TRG_TENTATIVE_SCORE', 'TRG_DOC_STATUT_QCM',
                              'TRG_DOC_STATUT_FICHE', 'TRG_AUDIT_DOCUMENT', 'TRG_AUDIT_TENTATIVE')
       AND t.STATUS = 'ENABLED' AND o.STATUS = 'VALID';
    SELECT LISTAGG(NAME, ', ') WITHIN GROUP (ORDER BY NAME) INTO v_liste
      FROM (SELECT DISTINCT NAME FROM USER_ERRORS WHERE TYPE = 'TRIGGER');
    IF v_nb <> 6 OR v_liste IS NOT NULL THEN
        RAISE_APPLICATION_ERROR(-20999, v_nb || ' trigger(s) valides sur 6. En erreur : ' || v_liste);
    END IF;
    DBMS_OUTPUT.PUT_LINE('6 triggers créés, valides et activés');
END;
/
