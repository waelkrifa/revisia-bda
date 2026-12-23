-- =====================================================================
-- RevisIA - tests/test_securite.sql
-- Vérifie, connecté en REVISIA_APP (le compte du backend), que :
--   - les vues et les packages sont accessibles,
--   - les tables ne le sont pas (ni en lecture ni en écriture),
--   - les bonnes réponses ne sont pas lisibles pendant un QCM.
-- Lancement (depuis une session quelconque, mot de passe en argument) :
--   sqlplus -s REVISIA/...@FREEPDB1 @tests/test_securite.sql "<DB_PASSWORD>"
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET VERIFY OFF
SET SQLBLANKLINES ON
SET DEFINE ON
CONNECT REVISIA_APP/"&1"@FREEPDB1
SET DEFINE OFF
SET SERVEROUTPUT ON SIZE UNLIMITED

-- le backend fait la même chose à chaque connexion du pool : les noms
-- d'objets sans préfixe sont cherchés dans le schéma REVISIA
ALTER SESSION SET CURRENT_SCHEMA = REVISIA;

-- compteurs du bilan, repris par lancer_tous_les_tests.sql
VARIABLE nb_ok    NUMBER
VARIABLE nb_echec NUMBER
EXEC :nb_ok := 0; :nb_echec := 0;

PROMPT === Tests de sécurité (connecté en REVISIA_APP) ===
DECLARE
    v_nb      PLS_INTEGER;
    v_id      NUMBER;
    v_echecs  PLS_INTEGER := 0;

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

    -- exécute un ordre et renvoie le code d'erreur Oracle (0 si succès).
    -- SQL dynamique : un ordre statique sur une table invisible ne
    -- compilerait même pas.
    FUNCTION code_erreur (p_sql IN VARCHAR2) RETURN PLS_INTEGER IS
    BEGIN
        EXECUTE IMMEDIATE p_sql;
        RETURN 0;
    EXCEPTION
        WHEN OTHERS THEN RETURN SQLCODE;
    END code_erreur;
BEGIN
    verifier(SYS_CONTEXT('USERENV', 'SESSION_USER') = 'REVISIA_APP', 'session ouverte en REVISIA_APP');

    -- lecture des vues autorisée
    SELECT COUNT(*) INTO v_nb FROM v_tableau_bord;
    verifier(v_nb >= 3, 'SELECT sur v_tableau_bord autorisé');
    SELECT COUNT(*) INTO v_nb FROM v_progression_matiere WHERE UTILISATEUR_ID = 2;
    verifier(v_nb = 2, 'SELECT sur v_progression_matiere autorisé');
    SELECT COUNT(*) INTO v_nb FROM mv_stats_globales;
    verifier(v_nb = 1, 'SELECT sur mv_stats_globales autorisé');

    -- tables inaccessibles : Oracle répond « n'existe pas » (ORA-00942)
    -- plutôt que « interdit », pour ne pas révéler leur existence
    verifier(code_erreur('SELECT COUNT(*) FROM UTILISATEUR') = -942,
             'SELECT direct sur UTILISATEUR refusé (ORA-00942)');
    verifier(code_erreur('INSERT INTO MATIERE (UTILISATEUR_ID, NOM) VALUES (2, ''Piratage'')') = -942,
             'INSERT direct dans MATIERE refusé (ORA-00942)');
    verifier(code_erreur('UPDATE TENTATIVE SET SCORE = 100') = -942,
             'UPDATE direct du score d''une tentative refusé (ORA-00942)');
    verifier(code_erreur('DELETE FROM JOURNAL_AUDIT') = -942,
             'DELETE dans le journal d''audit refusé (ORA-00942)');
    verifier(code_erreur('SELECT EST_CORRECT FROM v_qcm_choix') = -904,
             'v_qcm_choix ne contient pas la bonne réponse (ORA-00904)');

    -- les packages, eux, peuvent écrire (droits de leur propriétaire)
    pkg_compte.creer_matiere(2, 'Matière créée par REVISIA_APP', '#4F46E5', v_id);
    SELECT COUNT(*) INTO v_nb FROM v_progression_matiere WHERE MATIERE_ID = v_id;
    verifier(v_nb = 1, 'pkg_compte.creer_matiere autorisé et visible dans la vue');

    ROLLBACK;
END;
/

-- Bilan du script, repris par lancer_tous_les_tests.sql
SET TERMOUT OFF
COLUMN c_ok    NEW_VALUE ok_securite
COLUMN c_echec NEW_VALUE echec_securite
SELECT TO_CHAR(:nb_ok) AS c_ok, TO_CHAR(:nb_echec) AS c_echec FROM DUAL;
SET TERMOUT ON

BEGIN
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'Bilan test_securite.sql : ' || :nb_ok || ' OK, ' || :nb_echec || ' ECHEC');
END;
/
