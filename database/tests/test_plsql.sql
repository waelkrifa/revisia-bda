-- =====================================================================
-- RevisIA - tests/test_plsql.sql
-- Tests de bout en bout de la logique métier PL/SQL :
--   1. création d'un QCM complet (pkg_qcm.creer_qcm + ajouter_question)
--   2. tentative complète avec score attendu (pkg_qcm)
--   3. algorithme SM-2 avec les qualités 5, 5 puis 2 (pkg_revision)
--   4. trigger de statut : génération refusée sur un document non
--      indexé (ORA-20010)
--   5. trigger composé : INSERT de plusieurs réponses en une instruction
--   6. fiche structurée JSON : schéma JSON et JSON_TABLE
-- Chaque cas est un bloc anonyme qui affiche OK ou ECHEC. Un échec
-- d'assertion n'arrête pas le script (il est compté) ; une erreur
-- inattendue l'arrête (WHENEVER SQLERROR).
-- Toutes les modifications sont annulées (ROLLBACK) : le script peut
-- être relancé autant de fois que voulu sur les données de test.
-- Lancement : sqlplus REVISIA/...@FREEPDB1 @tests/test_plsql.sql
--   ou via tests/lancer_tous_les_tests.sql
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET VERIFY OFF
SET LINESIZE 200

-- compteurs partagés par les blocs (variables SQL*Plus)
VARIABLE nb_ok    NUMBER
VARIABLE nb_echec NUMBER
-- identifiants créés au cas 1, réutilisés par les cas suivants
VARIABLE qcm_id   NUMBER
VARIABLE carte_id NUMBER
EXEC :nb_ok := 0; :nb_echec := 0;

PROMPT
PROMPT === Tests PL/SQL de la logique métier

-- ---------------------------------------------------------------------
-- 1. Création d'un QCM de 4 questions sur le document 1 (INDEXE, Amine)
-- ---------------------------------------------------------------------
DECLARE
    v_qcm       QCM.ID%TYPE;
    v_question  QUESTION.ID%TYPE;
    v_libelles  pkg_qcm.t_libelles;
    v_corrects  pkg_qcm.t_indicateurs;
    v_nb        PLS_INTEGER;

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
            :nb_ok := :nb_ok + 1;
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            :nb_echec := :nb_echec + 1;
        END IF;
    END verifier;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- 1. Création d''un QCM');
    pkg_qcm.creer_qcm(1, 'QCM de test PL/SQL', 4, 'MOYEN', v_qcm);

    -- 4 questions, la bonne réponse est toujours le choix A ; chaque
    -- question cite un passage du document 1 (chunks 1 à 4)
    FOR i IN 1 .. 4 LOOP
        v_libelles(1) := 'Bonne réponse ' || i;
        v_libelles(2) := 'Distracteur ' || i || 'b';
        v_libelles(3) := 'Distracteur ' || i || 'c';
        v_libelles(4) := 'Distracteur ' || i || 'd';
        v_corrects(1) := 1; v_corrects(2) := 0; v_corrects(3) := 0; v_corrects(4) := 0;
        pkg_qcm.ajouter_question(v_qcm, 'Question de test ' || i, 'Explication ' || i, i,
                                 v_libelles, v_corrects, v_question);
    END LOOP;

    SELECT COUNT(*) INTO v_nb FROM QUESTION WHERE QCM_ID = v_qcm;
    verifier(v_nb = 4, 'creer_qcm + ajouter_question : 4 questions enregistrées');

    SELECT COUNT(*) INTO v_nb
      FROM CHOIX c JOIN QUESTION q ON q.ID = c.QUESTION_ID
     WHERE q.QCM_ID = v_qcm;
    verifier(v_nb = 16, '16 choix enregistrés (4 par question)');

    SELECT COUNT(*) INTO v_nb
      FROM CHOIX c JOIN QUESTION q ON q.ID = c.QUESTION_ID
     WHERE q.QCM_ID = v_qcm AND c.EST_CORRECT = 1;
    verifier(v_nb = 4, 'exactement une bonne réponse par question');

    SELECT COUNT(*) INTO v_nb FROM v_qcm_questions WHERE QCM_ID = v_qcm AND NUMERO BETWEEN 1 AND 4;
    verifier(v_nb = 4, 'questions numérotées de 1 à 4 dans v_qcm_questions');

    :qcm_id := v_qcm;
END;
/

-- ---------------------------------------------------------------------
-- 2. Tentative complète : 3 bonnes réponses sur 4 -> score 75
-- ---------------------------------------------------------------------
DECLARE
    v_tent    TENTATIVE.ID%TYPE;
    v_juste   REPONSE.EST_JUSTE%TYPE;
    v_score   TENTATIVE.SCORE%TYPE;
    v_cartes  PLS_INTEGER;
    v_statut  TENTATIVE.STATUT%TYPE;
    v_nb      PLS_INTEGER;
    v_justes  PLS_INTEGER := 0;

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
            :nb_ok := :nb_ok + 1;
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            :nb_echec := :nb_echec + 1;
        END IF;
    END verifier;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- 2. Tentative complète');
    pkg_qcm.demarrer_tentative(:qcm_id, 2, v_tent);

    -- questions 1 à 3 : choix A (juste) ; question 4 : dernier choix (faux)
    FOR q IN (SELECT ID, ROW_NUMBER() OVER (ORDER BY ID) AS NUM
                FROM QUESTION WHERE QCM_ID = :qcm_id) LOOP
        FOR c IN (SELECT ID FROM CHOIX
                   WHERE QUESTION_ID = q.ID
                   ORDER BY CASE WHEN q.NUM < 4 THEN ID ELSE -ID END
                   FETCH FIRST 1 ROW ONLY) LOOP
            pkg_qcm.enregistrer_reponse(v_tent, q.ID, c.ID, v_juste);
            v_justes := v_justes + v_juste;
        END LOOP;
    END LOOP;
    verifier(v_justes = 3, 'enregistrer_reponse : 3 réponses justes sur 4 détectées');

    -- le trigger composé tient le score à jour pendant la tentative
    SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
    verifier(v_score = 75, 'score provisoire recalculé par le trigger composé = 75 (obtenu ' || v_score || ')');

    pkg_qcm.terminer_tentative(v_tent, v_score, v_cartes);
    SELECT STATUT INTO v_statut FROM TENTATIVE WHERE ID = v_tent;
    verifier(v_score = 75,           'terminer_tentative : score final 75 % (obtenu ' || v_score || ')');
    verifier(v_statut = 'TERMINEE',  'la tentative passe au statut TERMINEE');
    verifier(v_cartes = 1,           '1 carte de révision créée pour la question ratée');

    SELECT COUNT(*) INTO v_nb FROM v_correction WHERE TENTATIVE_ID = v_tent;
    verifier(v_nb = 4, 'la correction est visible dans v_correction après la fin');

    SELECT c.ID INTO :carte_id
      FROM CARTE_REVISION c
      JOIN QUESTION q ON q.ID = c.QUESTION_ID
     WHERE q.QCM_ID = :qcm_id AND c.UTILISATEUR_ID = 2;
END;
/

-- ---------------------------------------------------------------------
-- 3. SM-2 : qualités 5, 5 puis 2 sur la carte créée au cas 2
--    EF' = EF + (0,1 - (5 - q) x (0,08 + (5 - q) x 0,02))
--    départ      : EF 2,50  I 0 j  n 0
--    q = 5       : EF 2,60  I 1 j  n 1   (première réussite : 1 jour)
--    q = 5       : EF 2,70  I 6 j  n 2   (deuxième réussite : 6 jours)
--    q = 2       : EF 2,38  I 1 j  n 0   (échec : la série recommence)
-- ---------------------------------------------------------------------
DECLARE
    v_carte  CARTE_REVISION%ROWTYPE;
    v_hist   PLS_INTEGER;
    v_simu   PLS_INTEGER;

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
            :nb_ok := :nb_ok + 1;
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            :nb_echec := :nb_echec + 1;
        END IF;
    END verifier;

    PROCEDURE lire IS
    BEGIN
        SELECT * INTO v_carte FROM CARTE_REVISION WHERE ID = :carte_id;
    END lire;

    FUNCTION etat RETURN VARCHAR2 IS
    BEGIN
        RETURN 'EF ' || TO_CHAR(v_carte.FACILITE, 'FM0.00') || ', I ' || v_carte.INTERVALLE_JOURS
               || ' j, n ' || v_carte.REPETITIONS;
    END etat;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- 3. Algorithme SM-2');
    lire;
    verifier(v_carte.FACILITE = 2.5 AND v_carte.REPETITIONS = 0,
             'carte neuve : ' || etat);

    v_simu := pkg_revision.simuler_intervalle(:carte_id, 5);
    pkg_revision.maj_carte_sm2(:carte_id, 5);
    lire;
    verifier(v_carte.FACILITE = 2.6 AND v_carte.INTERVALLE_JOURS = 1 AND v_carte.REPETITIONS = 1,
             'qualité 5 : ' || etat || ' (attendu EF 2.60, I 1 j, n 1)');
    verifier(v_simu = v_carte.INTERVALLE_JOURS,
             'simuler_intervalle annonçait le même intervalle (' || v_simu || ' j)');
    verifier(v_carte.PROCHAINE_DATE = TRUNC(SYSDATE) + 1, 'prochaine révision demain');

    pkg_revision.maj_carte_sm2(:carte_id, 5);
    lire;
    verifier(v_carte.FACILITE = 2.7 AND v_carte.INTERVALLE_JOURS = 6 AND v_carte.REPETITIONS = 2,
             'qualité 5 : ' || etat || ' (attendu EF 2.70, I 6 j, n 2)');

    pkg_revision.maj_carte_sm2(:carte_id, 2);
    lire;
    verifier(v_carte.FACILITE = 2.38 AND v_carte.INTERVALLE_JOURS = 1 AND v_carte.REPETITIONS = 0,
             'qualité 2 : ' || etat || ' (attendu EF 2.38, I 1 j, n 0)');

    SELECT COUNT(*) INTO v_hist FROM HISTORIQUE_REVISION WHERE CARTE_ID = :carte_id;
    verifier(v_hist = 3, '3 révisions tracées dans HISTORIQUE_REVISION');

    BEGIN
        pkg_revision.maj_carte_sm2(:carte_id, 6);
        verifier(FALSE, 'qualité 6 refusée (ORA-20030)');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20030, 'qualité 6 refusée (ORA-20030)');
    END;
END;
/

-- ---------------------------------------------------------------------
-- 4. Trigger de statut : un document EN_ATTENTE ne peut recevoir ni
--    QCM ni fiche (ORA-20010)
-- ---------------------------------------------------------------------
DECLARE
    v_doc    DOCUMENT.ID%TYPE;
    v_qcm    QCM.ID%TYPE;
    v_fiche  FICHE.ID%TYPE;
    v_statut DOCUMENT.STATUT%TYPE;

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
            :nb_ok := :nb_ok + 1;
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            :nb_echec := :nb_echec + 1;
        END IF;
    END verifier;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- 4. Trigger de statut (ORA-20010)');
    pkg_document.ajouter_document(1, 'Document non indexé', 'PDF', 3, v_doc);
    SELECT STATUT INTO v_statut FROM DOCUMENT WHERE ID = v_doc;
    verifier(v_statut = 'EN_ATTENTE', 'nouveau document au statut EN_ATTENTE');

    BEGIN
        pkg_qcm.creer_qcm(v_doc, 'QCM interdit', 5, 'FACILE', v_qcm);
        verifier(FALSE, 'QCM refusé sur un document EN_ATTENTE (ORA-20010)');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20010, 'QCM refusé sur un document EN_ATTENTE (ORA-20010)');
    END;

    BEGIN
        pkg_document.enregistrer_fiche(v_doc, 'Fiche interdite', 'contenu', v_fiche);
        verifier(FALSE, 'fiche refusée sur un document EN_ATTENTE (ORA-20010)');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20010, 'fiche refusée sur un document EN_ATTENTE (ORA-20010)');
    END;

    -- même refus par un INSERT direct, hors package : la règle est
    -- garantie par la base, pas par l'application
    BEGIN
        INSERT INTO QCM (DOCUMENT_ID, TITRE, NB_QUESTIONS) VALUES (v_doc, 'QCM direct', 5);
        verifier(FALSE, 'INSERT direct dans QCM refusé aussi (ORA-20010)');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20010, 'INSERT direct dans QCM refusé aussi (ORA-20010)');
    END;
END;
/

-- ---------------------------------------------------------------------
-- 5. Trigger composé : 3 réponses insérées en UNE instruction
--    (INSERT ... SELECT). Un trigger de ligne simple lèverait ORA-04091
--    (démonstration dans test_triggers.sql) ; le trigger composé
--    recalcule le score une seule fois, après l'instruction.
-- ---------------------------------------------------------------------
DECLARE
    v_tent   TENTATIVE.ID%TYPE;
    v_score  TENTATIVE.SCORE%TYPE;
    v_nb     PLS_INTEGER;
    v_justes PLS_INTEGER;

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
            :nb_ok := :nb_ok + 1;
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            :nb_echec := :nb_echec + 1;
        END IF;
    END verifier;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- 5. Trigger composé sur un INSERT multi-lignes');
    pkg_qcm.demarrer_tentative(:qcm_id, 2, v_tent);

    -- bonne réponse (choix A) aux 3 premières questions ; EST_JUSTE est
    -- volontairement fourni à 0 : trg_reponse_correction le corrige
    INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE)
    SELECT v_tent, q.ID, (SELECT MIN(c.ID) FROM CHOIX c WHERE c.QUESTION_ID = q.ID), 0
      FROM QUESTION q
     WHERE q.QCM_ID = :qcm_id
     ORDER BY q.ID
     FETCH FIRST 3 ROWS ONLY;
    v_nb := SQL%ROWCOUNT;
    verifier(v_nb = 3, 'INSERT ... SELECT de 3 réponses sans ORA-04091');

    SELECT SUM(EST_JUSTE) INTO v_justes FROM REPONSE WHERE TENTATIVE_ID = v_tent;
    verifier(v_justes = 3, 'EST_JUSTE corrigé par trg_reponse_correction (3 justes)');

    SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
    verifier(v_score = 75, 'score recalculé après l''instruction = 75 (obtenu ' || v_score || ')');

    -- mise à jour multi-lignes : toutes les réponses changent de choix
    UPDATE REPONSE r
       SET r.CHOIX_ID = (SELECT MAX(c.ID) FROM CHOIX c WHERE c.QUESTION_ID = r.QUESTION_ID)
     WHERE r.TENTATIVE_ID = v_tent;
    SELECT SCORE INTO v_score FROM TENTATIVE WHERE ID = v_tent;
    verifier(v_score = 0, 'UPDATE multi-lignes vers de mauvais choix : score 0 (obtenu ' || v_score || ')');
END;
/

-- ---------------------------------------------------------------------
-- 6. Fiche structurée JSON (11_fiche_json.sql) : enregistrement par
--    pkg_fiche, lecture des notions par JSON_TABLE (v_fiche_notions),
--    refus d'un JSON hors schéma par la contrainte ck_fiche_json
-- ---------------------------------------------------------------------
DECLARE
    v_fiche  FICHE.ID%TYPE;
    v_nb     PLS_INTEGER;
    v_terme  VARCHAR2(200);
    c_json   CONSTANT VARCHAR2(2000) := '{"titre":"Fiche JSON","resume":"Résumé.",'
        || '"objectifs":[],"notions":[{"terme":"B-tree","definition":"Arbre équilibré","page":2}],'
        || '"sections":[],"comparaison":null,"exemple":null,"pieges":[],'
        || '"a_retenir":["Un index accélère la lecture"],"mini_quiz":[]}';

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
            :nb_ok := :nb_ok + 1;
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            :nb_echec := :nb_echec + 1;
        END IF;
    END verifier;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- 6. Fiche structurée JSON');
    pkg_fiche.enregistrer_fiche_json(1, c_json, '# Fiche JSON', v_fiche);
    SELECT COUNT(*), MAX(TERME) INTO v_nb, v_terme FROM v_fiche_notions WHERE FICHE_ID = v_fiche;
    verifier(v_nb = 1 AND v_terme = 'B-tree', 'v_fiche_notions extrait la notion B-tree avec JSON_TABLE');
    BEGIN
        pkg_fiche.enregistrer_fiche_json(1, REPLACE(c_json, '"page":2', '"page":"deux"'), 'x', v_fiche);
        verifier(FALSE, 'une page non numérique devait être refusée');
    EXCEPTION
        WHEN pkg_fiche.e_schema_json THEN
            verifier(TRUE, 'page non numérique refusée par le schéma JSON (ORA-20060)');
    END;
END;
/

-- toutes les données de test sont annulées
ROLLBACK;

-- Bilan du script, repris par lancer_tous_les_tests.sql (les variables
-- de substitution survivent aux sous-scripts, pas les variables liées)
SET TERMOUT OFF
COLUMN c_ok    NEW_VALUE ok_plsql
COLUMN c_echec NEW_VALUE echec_plsql
SELECT TO_CHAR(:nb_ok) AS c_ok, TO_CHAR(:nb_echec) AS c_echec FROM DUAL;
SET TERMOUT ON

BEGIN
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'Bilan test_plsql.sql : ' || :nb_ok || ' OK, ' || :nb_echec || ' ECHEC');
END;
/
