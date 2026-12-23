-- =====================================================================
-- RevisIA - tests/test_triggers.sql
-- Prouve le fonctionnement de chaque trigger de 06_triggers.sql, et
-- démontre l'erreur ORA-04091 (table mutante) qu'évite le trigger composé.
-- À exécuter en REVISIA après 06_triggers.sql, sur les données de test.
-- Toutes les modifications de données sont annulées (ROLLBACK).
--
-- Attention : la démonstration (partie 5) crée puis supprime un trigger
-- et désactive temporairement trg_tentative_score. Ces ordres DDL
-- valident implicitement la transaction : ils ne sont lancés qu'entre
-- deux ROLLBACK, quand aucune donnée n'est en attente.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200

-- Remise en état si une exécution précédente s'est interrompue au milieu
-- de la démonstration
BEGIN
    EXECUTE IMMEDIATE 'DROP TRIGGER trg_tentative_score_simple';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE <> -4080 THEN RAISE; END IF;   -- ORA-04080 : trigger inexistant
END;
/
ALTER TRIGGER trg_tentative_score ENABLE;

-- compteurs du bilan, repris par lancer_tous_les_tests.sql
VARIABLE nb_ok    NUMBER
VARIABLE nb_echec NUMBER
EXEC :nb_ok := 0; :nb_echec := 0;

PROMPT
PROMPT === Tests des triggers (parties 1 à 4)
DECLARE
    v_echecs  PLS_INTEGER := 0;
    v_nb      PLS_INTEGER;
    v_doc     DOCUMENT.ID%TYPE;
    v_qcm     QCM.ID%TYPE;
    v_tent    TENTATIVE.ID%TYPE;
    v_score   TENTATIVE.SCORE%TYPE;
    v_juste   REPONSE.EST_JUSTE%TYPE;
    v_cartes  PLS_INTEGER;
    v_journal JOURNAL_AUDIT%ROWTYPE;
    v_avant   NUMBER;

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
            :nb_ok := :nb_ok + 1;
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            v_echecs := v_echecs + 1;
            :nb_echec := :nb_echec + 1;
        END IF;
    END verifier;
BEGIN
    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- 1. trg_reponse_correction');
    pkg_qcm.demarrer_tentative(1, 3, v_tent);
    -- insertion directe, hors package, avec une valeur EST_JUSTE fausse :
    -- le choix 1 (INNER JOIN) est faux pour la question 1
    INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (v_tent, 1, 1, 1)
    RETURNING EST_JUSTE INTO v_juste;
    verifier(v_juste = 0, 'EST_JUSTE = 1 fourni pour un choix faux : le trigger le corrige en 0');
    UPDATE REPONSE SET CHOIX_ID = 2 WHERE TENTATIVE_ID = v_tent AND QUESTION_ID = 1
    RETURNING EST_JUSTE INTO v_juste;
    verifier(v_juste = 1, 'changement pour le bon choix (UPDATE OF CHOIX_ID) : EST_JUSTE passe à 1');
    BEGIN
        INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID) VALUES (v_tent, 2, 1);
        verifier(FALSE, 'le trigger devait refuser un choix d''une autre question');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20011, 'choix d''une autre question refusé (ORA-20011)');
    END;

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- 2. trg_tentative_score (trigger composé)');
    SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
    verifier(v_score = 20, 'après 1 bonne réponse sur 5, score provisoire = 20');
    -- les 4 autres réponses en une seule instruction INSERT ... SELECT :
    -- bonne réponse aux questions 2 et 3, mauvaise aux questions 4 et 5
    INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID)
    SELECT v_tent, q.ID,
           (SELECT MIN(c.ID) FROM CHOIX c
             WHERE c.QUESTION_ID = q.ID AND c.EST_CORRECT = CASE WHEN q.ID <= 3 THEN 1 ELSE 0 END)
      FROM QUESTION q
     WHERE q.QCM_ID = 1 AND q.ID > 1;
    v_nb := SQL%ROWCOUNT;
    SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
    verifier(v_nb = 4 AND v_score = 60, 'INSERT ... SELECT de 4 lignes : pas d''ORA-04091, score = 60');
    pkg_qcm.terminer_tentative(v_tent, v_score, v_cartes);
    verifier(v_score = 60, 'terminer_tentative confirme le même score (60)');

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- 3. trg_doc_statut_qcm et trg_doc_statut_fiche');
    pkg_document.ajouter_document(1, 'Document en cours d''import', 'PDF', 2, v_doc);
    BEGIN
        pkg_qcm.creer_qcm(v_doc, 'QCM prématuré', 5, 'MOYEN', v_qcm);
        verifier(FALSE, 'creer_qcm devait être refusé sur un document EN_ATTENTE');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20010, 'QCM refusé sur un document EN_ATTENTE (ORA-20010)');
            DBMS_OUTPUT.PUT_LINE('       ' || SQLERRM);
    END;
    BEGIN
        INSERT INTO FICHE (DOCUMENT_ID, TITRE, CONTENU) VALUES (v_doc, 'Fiche prématurée', 'x');
        verifier(FALSE, 'la fiche devait être refusée sur un document EN_ATTENTE');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20010, 'fiche refusée sur un document EN_ATTENTE (ORA-20010)');
    END;
    pkg_qcm.creer_qcm(3, 'QCM autorisé', 5, 'MOYEN', v_qcm);
    verifier(v_qcm IS NOT NULL, 'QCM accepté sur un document INDEXE');

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- 4. trg_audit_document et trg_audit_tentative');
    SELECT NVL(MAX(ID), 0) INTO v_avant FROM JOURNAL_AUDIT;
    DBMS_SESSION.SET_IDENTIFIER('sarra@revisia.tn');
    UPDATE DOCUMENT SET STATUT = 'ERREUR' WHERE ID = v_doc;
    DELETE FROM DOCUMENT WHERE ID = v_doc;
    DBMS_SESSION.CLEAR_IDENTIFIER;
    SELECT COUNT(*) INTO v_nb FROM JOURNAL_AUDIT
     WHERE ID > v_avant AND TABLE_NOM = 'DOCUMENT' AND UTILISATEUR = 'REVISIA';
    verifier(v_nb = 2, 'UPDATE puis DELETE d''un document : 2 lignes d''audit, UTILISATEUR = REVISIA');
    SELECT * INTO v_journal FROM JOURNAL_AUDIT
     WHERE ID > v_avant AND OPERATION = 'UPDATE' AND TABLE_NOM = 'DOCUMENT';
    verifier(v_journal.DETAILS LIKE '[sarra@revisia.tn]%STATUT EN_ATTENTE -> ERREUR',
             'détails : ' || v_journal.DETAILS);

    SELECT NVL(MAX(ID), 0) INTO v_avant FROM JOURNAL_AUDIT;
    pkg_qcm.demarrer_tentative(2, 3, v_tent);
    pkg_qcm.enregistrer_reponse(v_tent, 6, 22, v_juste);
    pkg_qcm.enregistrer_reponse(v_tent, 7, 27, v_juste);
    pkg_qcm.terminer_tentative(v_tent, v_score, v_cartes);
    SELECT COUNT(*) INTO v_nb FROM JOURNAL_AUDIT WHERE ID > v_avant AND TABLE_NOM = 'TENTATIVE';
    verifier(v_nb = 2, 'tentative : INSERT + UPDATE de statut audités, pas les scores provisoires (2 lignes)');
    FOR l IN (SELECT OPERATION, DETAILS FROM JOURNAL_AUDIT
               WHERE ID > v_avant AND TABLE_NOM = 'TENTATIVE' ORDER BY ID) LOOP
        DBMS_OUTPUT.PUT_LINE('       ' || RPAD(l.OPERATION, 7) || l.DETAILS);
    END LOOP;

    ROLLBACK;
    IF v_echecs > 0 THEN
        DBMS_OUTPUT.PUT_LINE(v_echecs || ' test(s) en échec dans les parties 1 à 4');
    END IF;
END;
/


-- =====================================================================
-- 5. Démonstration : pourquoi un trigger composé ?
--    Même opération dans les deux cas : Sarra commence le QCM 1, répond
--    à la question 1 (INSERT d'une ligne), puis aux questions 2 à 5 en
--    une seule instruction (INSERT ... SELECT de 4 lignes).
--    Le résultat de 5a est gardé dans une variable SQL*Plus et vérifié
--    seulement après la remise en place du trigger composé : la base
--    n'est jamais laissée avec le trigger de démonstration.
-- =====================================================================
VARIABLE nb_ora_04091 NUMBER
EXEC :nb_ora_04091 := 0

PROMPT
PROMPT === 5. Démonstration de la table mutante (ORA-04091)
PROMPT
PROMPT --- 5a. Trigger de ligne simple à la place du trigger composé
ALTER TRIGGER trg_tentative_score DISABLE;

CREATE OR REPLACE TRIGGER trg_tentative_score_simple
AFTER INSERT ON REPONSE
FOR EACH ROW
BEGIN
    -- lit REPONSE pendant que l'instruction qui la modifie s'exécute
    UPDATE TENTATIVE t
       SET t.SCORE = ROUND(100
               * (SELECT NVL(SUM(r.EST_JUSTE), 0) FROM REPONSE r WHERE r.TENTATIVE_ID = :NEW.TENTATIVE_ID)
               / (SELECT COUNT(*) FROM QUESTION q WHERE q.QCM_ID = t.QCM_ID), 2)
     WHERE t.ID = :NEW.TENTATIVE_ID;
END;
/

DECLARE
    v_tent   TENTATIVE.ID%TYPE;
    v_score  TENTATIVE.SCORE%TYPE;
BEGIN
    pkg_qcm.demarrer_tentative(1, 3, v_tent);

    DBMS_OUTPUT.PUT_LINE('INSERT INTO REPONSE ... VALUES      (question 1, une ligne)');
    BEGIN
        INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID) VALUES (v_tent, 1, 2);
        SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
        DBMS_OUTPUT.PUT_LINE('  -> réussit, score = ' || v_score);
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -4091 THEN :nb_ora_04091 := :nb_ora_04091 + 1; END IF;
            DBMS_OUTPUT.PUT_LINE('  -> ÉCHEC');
            DBMS_OUTPUT.PUT_LINE('     ' || REPLACE(RTRIM(SQLERRM, CHR(10)), CHR(10), CHR(10) || '     '));
    END;

    DBMS_OUTPUT.PUT_LINE('INSERT INTO REPONSE ... SELECT      (questions 2 à 5, 4 lignes)');
    BEGIN
        INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID)
        SELECT v_tent, q.ID,
               (SELECT MIN(c.ID) FROM CHOIX c
                 WHERE c.QUESTION_ID = q.ID AND c.EST_CORRECT = CASE WHEN q.ID <= 3 THEN 1 ELSE 0 END)
          FROM QUESTION q
         WHERE q.QCM_ID = 1 AND q.ID > 1;
        DBMS_OUTPUT.PUT_LINE('  -> réussit, ' || SQL%ROWCOUNT || ' lignes');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -4091 THEN :nb_ora_04091 := :nb_ora_04091 + 1; END IF;
            DBMS_OUTPUT.PUT_LINE('  -> ÉCHEC');
            DBMS_OUTPUT.PUT_LINE('     ' || REPLACE(RTRIM(SQLERRM, CHR(10)), CHR(10), CHR(10) || '     '));
    END;
    ROLLBACK;
END;
/

PROMPT
PROMPT --- 5b. Trigger composé remis en place, même opération
DROP TRIGGER trg_tentative_score_simple;
ALTER TRIGGER trg_tentative_score ENABLE;

DECLARE
    v_tent   TENTATIVE.ID%TYPE;
    v_score  TENTATIVE.SCORE%TYPE;
    v_nb     PLS_INTEGER;
BEGIN
    pkg_qcm.demarrer_tentative(1, 3, v_tent);

    DBMS_OUTPUT.PUT_LINE('INSERT INTO REPONSE ... VALUES      (question 1, une ligne)');
    INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID) VALUES (v_tent, 1, 2);
    SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
    DBMS_OUTPUT.PUT_LINE('  -> réussit, score = ' || v_score);

    DBMS_OUTPUT.PUT_LINE('INSERT INTO REPONSE ... SELECT      (questions 2 à 5, 4 lignes)');
    INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID)
    SELECT v_tent, q.ID,
           (SELECT MIN(c.ID) FROM CHOIX c
             WHERE c.QUESTION_ID = q.ID AND c.EST_CORRECT = CASE WHEN q.ID <= 3 THEN 1 ELSE 0 END)
      FROM QUESTION q
     WHERE q.QCM_ID = 1 AND q.ID > 1;
    v_nb := SQL%ROWCOUNT;
    SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
    DBMS_OUTPUT.PUT_LINE('  -> réussit, ' || v_nb || ' lignes, score recalculé une seule fois = ' || v_score);
    ROLLBACK;

    IF v_score <> 60 THEN
        RAISE_APPLICATION_ERROR(-20999, 'ECHEC : score 60 attendu, obtenu ' || v_score);
    END IF;
END;
/

-- Verdict, une fois la base remise dans son état normal
DECLARE
    v_statut USER_TRIGGERS.STATUS%TYPE;
    v_nb     PLS_INTEGER;
BEGIN
    SELECT STATUS INTO v_statut FROM USER_TRIGGERS WHERE TRIGGER_NAME = 'TRG_TENTATIVE_SCORE';
    SELECT COUNT(*) INTO v_nb FROM USER_TRIGGERS WHERE TRIGGER_NAME = 'TRG_TENTATIVE_SCORE_SIMPLE';
    IF v_statut <> 'ENABLED' OR v_nb > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, 'État des triggers incorrect après la démonstration');
    END IF;
    IF :nb_ora_04091 = 0 THEN
        RAISE_APPLICATION_ERROR(-20999, 'ECHEC de la démonstration : ORA-04091 attendue avec le trigger simple');
    END IF;
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'OK     trigger simple : ' || :nb_ora_04091 || ' instruction(s) sur 2 en ORA-04091');
    DBMS_OUTPUT.PUT_LINE('OK     trigger composé : les 2 instructions réussissent, score = 60');
    :nb_ok := :nb_ok + 2;
END;
/

-- Bilan du script, repris par lancer_tous_les_tests.sql
SET TERMOUT OFF
COLUMN c_ok    NEW_VALUE ok_triggers
COLUMN c_echec NEW_VALUE echec_triggers
SELECT TO_CHAR(:nb_ok) AS c_ok, TO_CHAR(:nb_echec) AS c_echec FROM DUAL;
SET TERMOUT ON

BEGIN
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'Bilan test_triggers.sql : ' || :nb_ok || ' OK, ' || :nb_echec || ' ECHEC');
END;
/
