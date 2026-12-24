-- =====================================================================
-- RevisIA - 99_installer_tout.sql
-- Installe (ou réinstalle) toute la base dans l'ordre, connecté en
-- REVISIA sur FREEPDB1. Chaque script s'arrête à la première erreur
-- (WHENEVER SQLERROR EXIT FAILURE) : si ce script se termine avec un
-- code retour 0, toute l'installation a réussi.
--
-- Argument : mot de passe de REVISIA_APP (DB_PASSWORD du .env)
--   sqlplus -s REVISIA/...@FREEPDB1 @99_installer_tout.sql "<DB_PASSWORD>"
-- Les scripts scripts/reinitialiser_base.ps1 et .sh le font pour toi,
-- en lisant le .env au moment de l'exécution.
--
-- ATTENTION : 01_tables.sql supprime et recrée toutes les tables, les
-- données sont perdues et remplacées par les données de test.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET VERIFY OFF

PROMPT ===== 01 Tables
@@01_tables.sql
PROMPT ===== 02 Données de test
@@02_donnees_test.sql
PROMPT ===== 03 pkg_document
@@03_pkg_document.sql
PROMPT ===== 04 pkg_qcm
@@04_pkg_qcm.sql
PROMPT ===== 05 pkg_revision
@@05_pkg_revision.sql
PROMPT ===== 06 Triggers
@@06_triggers.sql
PROMPT ===== 07 Vues, recherche, job et sécurité
-- les scripts précédents désactivent la substitution (SET DEFINE OFF) :
-- on la réactive le temps de transmettre l'argument
SET DEFINE ON
@@07_vues_recherche_securite.sql "&1"
SET DEFINE OFF
PROMPT ===== 09 Paramètres et administration
@@09_parametres.sql
PROMPT ===== 11 Fiches structurées (JSON, JSON_TABLE)
@@11_fiche_json.sql

SET SERVEROUTPUT ON
SET FEEDBACK OFF
DECLARE
    v_nb_invalides PLS_INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_nb_invalides FROM USER_OBJECTS WHERE STATUS <> 'VALID' AND OBJECT_TYPE <> 'MATERIALIZED VIEW';
    IF v_nb_invalides > 0 THEN
        RAISE_APPLICATION_ERROR(-20099, v_nb_invalides || ' objet(s) invalide(s)');
    END IF;
    DBMS_OUTPUT.PUT_LINE('===== Installation terminée : aucun objet invalide');
    FOR r IN (SELECT OBJECT_TYPE, COUNT(*) AS NB FROM USER_OBJECTS
               WHERE OBJECT_NAME NOT LIKE 'SYS\_%' ESCAPE '\'
                 AND OBJECT_NAME NOT LIKE 'VECTOR$%'
               GROUP BY OBJECT_TYPE ORDER BY OBJECT_TYPE) LOOP
        DBMS_OUTPUT.PUT_LINE(RPAD(r.OBJECT_TYPE, 20) || r.NB);
    END LOOP;
END;
/
