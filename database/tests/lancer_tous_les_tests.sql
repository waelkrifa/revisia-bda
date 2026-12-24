-- =====================================================================
-- RevisIA - tests/lancer_tous_les_tests.sql
-- Lance tous les tests PL/SQL et affiche un récapitulatif OK / ECHEC :
--   test_plsql.sql     logique métier de bout en bout (QCM, SM-2...)
--   test_triggers.sql  chaque trigger + démonstration ORA-04091
--   test_securite.sql  droits du compte REVISIA_APP (lancé en dernier :
--                      il ouvre une session REVISIA_APP)
-- Les tests unitaires de chaque package (03, 04, 05, 07, 09, 11) tournent
-- à chaque installation par 99_installer_tout.sql.
--
-- Lancement depuis /database, connecté en REVISIA, avec le mot de passe
-- de REVISIA_APP (DB_PASSWORD du .env) en argument :
--   sqlplus -s REVISIA/...@FREEPDB1 @tests/lancer_tous_les_tests.sql "<DB_PASSWORD>"
-- Code de sortie : 0 si tout est OK, différent de 0 sinon.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET VERIFY OFF
SET TAB OFF

-- valeurs par défaut du bilan : si un script s'arrête sur une erreur
-- inattendue, SQL*Plus sort avant le récapitulatif avec un code d'erreur
DEFINE ok_plsql       = 0
DEFINE echec_plsql    = 0
DEFINE ok_triggers    = 0
DEFINE echec_triggers = 0
DEFINE ok_securite    = 0
DEFINE echec_securite = 0

-- le mot de passe est lu avant que les sous-scripts ne désactivent les
-- variables de substitution (SET DEFINE OFF)
SET DEFINE ON
DEFINE mdp_app = '&1'

@@test_plsql.sql
@@test_triggers.sql
SET DEFINE ON
@@test_securite.sql "&mdp_app"

SET DEFINE ON
SET SERVEROUTPUT ON SIZE UNLIMITED
DECLARE
    v_ok     PLS_INTEGER := 0;
    v_echec  PLS_INTEGER := 0;

    PROCEDURE ligne (p_script IN VARCHAR2, p_ok IN PLS_INTEGER, p_echec IN PLS_INTEGER) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(
            RPAD(CASE WHEN p_echec = 0 AND p_ok > 0 THEN 'OK' ELSE 'ECHEC' END, 7)
            || RPAD(p_script, 22) || LPAD(p_ok, 4) || ' OK  ' || LPAD(p_echec, 3) || ' ECHEC');
        v_ok    := v_ok + p_ok;
        v_echec := v_echec + p_echec;
    END ligne;
BEGIN
    DBMS_OUTPUT.PUT_LINE(CHR(10) || '================ Récapitulatif des tests PL/SQL ================');
    ligne('test_plsql.sql',    &ok_plsql,    &echec_plsql);
    ligne('test_triggers.sql', &ok_triggers, &echec_triggers);
    ligne('test_securite.sql', &ok_securite, &echec_securite);
    DBMS_OUTPUT.PUT_LINE('----------------------------------------------------------------');
    DBMS_OUTPUT.PUT_LINE(RPAD(CASE WHEN v_echec = 0 THEN 'OK' ELSE 'ECHEC' END, 7)
                         || RPAD('TOTAL', 22) || LPAD(v_ok, 4) || ' OK  ' || LPAD(v_echec, 3) || ' ECHEC');
    IF v_echec > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, v_echec || ' test(s) en échec');
    END IF;
END;
/
SET DEFINE OFF
