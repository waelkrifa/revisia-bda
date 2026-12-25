-- =====================================================================
-- RevisIA - 09_parametres.sql
-- Paramètres de l'application (table PARAMETRE, trigger d'audit) et
-- package pkg_admin pour l'écran « Base de données ».
-- À exécuter en REVISIA sur FREEPDB1, après 07. Relançable.
--
-- Codes d'erreur métier :
--   -20050  action réservée au rôle ADMIN
--   -20051  paramètre inconnu
--   -20052  valeur de paramètre invalide
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200

-- ---------------------------------------------------------------------
-- 1. Table PARAMETRE (clé / valeur)
--    Une table clé-valeur plutôt qu'une colonne par réglage : ajouter un
--    paramètre ne demande pas de modifier le schéma. La validation des
--    valeurs se fait dans pkg_admin.modifier_parametre.
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS PARAMETRE CASCADE CONSTRAINTS PURGE;

CREATE TABLE PARAMETRE (
    CLE          VARCHAR2(50 CHAR)   NOT NULL,
    VALEUR       VARCHAR2(400 CHAR)  NOT NULL,
    DESCRIPTION  VARCHAR2(400 CHAR),
    DATE_MAJ     TIMESTAMP           DEFAULT SYSTIMESTAMP NOT NULL,
    CONSTRAINT pk_parametre PRIMARY KEY (CLE)
);

COMMENT ON TABLE PARAMETRE IS 'Réglages de RevisIA modifiables par un administrateur';
COMMENT ON COLUMN PARAMETRE.DATE_MAJ IS 'Date de dernière modification, tenue à jour par trg_parametre_maj';

-- ---------------------------------------------------------------------
-- 2. Trigger : date de mise à jour et trace dans JOURNAL_AUDIT
--    BEFORE UPDATE pour pouvoir modifier :NEW.DATE_MAJ avant l'écriture.
--    L'INSERT dans JOURNAL_AUDIT, une autre table, ne provoque pas
--    d'erreur de table mutante.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_parametre_maj
BEFORE UPDATE ON PARAMETRE
FOR EACH ROW
DECLARE
    v_details VARCHAR2(4000);
BEGIN
    :NEW.DATE_MAJ := SYSTIMESTAMP;
    v_details := 'CLE=' || :NEW.CLE || ', VALEUR « ' || :OLD.VALEUR || ' » -> « ' || :NEW.VALEUR || ' »';
    IF SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') IS NOT NULL THEN
        v_details := '[' || SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') || '] ' || v_details;
    END IF;
    INSERT INTO JOURNAL_AUDIT (TABLE_NOM, OPERATION, UTILISATEUR, DETAILS)
    VALUES ('PARAMETRE', 'UPDATE', SYS_CONTEXT('USERENV', 'SESSION_USER'), SUBSTR(v_details, 1, 4000));
END trg_parametre_maj;
/

-- ---------------------------------------------------------------------
-- 3. Valeurs par défaut
-- ---------------------------------------------------------------------
INSERT INTO PARAMETRE (CLE, VALEUR, DESCRIPTION) VALUES
    ('fournisseur_ia', 'Groq', 'Fournisseur du modèle de langage (Groq, Ollama ou factice)'),
    ('modele', 'llama-3.3-70b-versatile', 'Nom du modèle de langage utilisé pour la génération'),
    ('taille_passage', '800', 'Taille cible d''un passage en caractères (100 à 4000)'),
    ('questions_par_qcm', '10', 'Nombre de questions proposé par défaut (1 à 30)'),
    ('cartes_depuis_erreurs', '1', 'Créer une carte de révision pour chaque question ratée (0 ou 1)'),
    ('rappel_quotidien', '1', 'Afficher le rappel des cartes dues (0 ou 1)');
COMMIT;

CREATE OR REPLACE VIEW v_parametres AS
SELECT CLE, VALEUR, DESCRIPTION, DATE_MAJ FROM PARAMETRE;

-- ---------------------------------------------------------------------
-- 4. Types SQL pour le comptage des lignes par table
--    Le nombre de lignes exact demande un COUNT(*) dynamique par table :
--    le résultat est rangé dans une collection, puis renvoyé comme un
--    curseur avec TABLE(). NUM_ROWS de USER_TABLES n'est qu'une
--    estimation datant du dernier calcul de statistiques.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TYPE t_compte_table FORCE AS OBJECT (
    TABLE_NOM  VARCHAR2(128),
    NB_LIGNES  NUMBER
);
/
CREATE OR REPLACE TYPE t_tab_compte_table FORCE AS TABLE OF t_compte_table;
/

-- ---------------------------------------------------------------------
-- 5. Package pkg_admin
--    Droits du propriétaire (AUTHID DEFINER) : appelé par REVISIA_APP,
--    il lit USER_TABLES / USER_OBJECTS du schéma REVISIA, sans que
--    REVISIA_APP n'ait accès au dictionnaire.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_admin AS

    c_err_reserve_admin       CONSTANT PLS_INTEGER := -20050;
    c_err_parametre_inconnu   CONSTANT PLS_INTEGER := -20051;
    c_err_valeur_invalide     CONSTANT PLS_INTEGER := -20052;

    e_reserve_admin      EXCEPTION;
    e_parametre_inconnu  EXCEPTION;
    e_valeur_invalide    EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_reserve_admin,     -20050);
    PRAGMA EXCEPTION_INIT(e_parametre_inconnu, -20051);
    PRAGMA EXCEPTION_INIT(e_valeur_invalide,   -20052);

    -- Colonnes : NB_TABLES, NB_PACKAGES, NB_TRIGGERS, NB_VUES, NB_INVALIDES
    FUNCTION resume RETURN SYS_REFCURSOR;

    -- Colonnes : TABLE_NOM, NB_LIGNES (tables de l'application)
    FUNCTION lister_tables RETURN SYS_REFCURSOR;

    -- Colonnes : NOM, TYPE, STATUT, DERNIERE_MODIF (objets PL/SQL et vues)
    FUNCTION lister_objets RETURN SYS_REFCURSOR;

    -- Colonnes : ID, TABLE_NOM, OPERATION, UTILISATEUR, DATE_OP, DETAILS
    FUNCTION journal (p_nb IN PLS_INTEGER DEFAULT 20) RETURN SYS_REFCURSOR;

    -- Modification d'un paramètre, réservée aux administrateurs
    PROCEDURE modifier_parametre (
        p_utilisateur_id IN UTILISATEUR.ID%TYPE,
        p_cle            IN PARAMETRE.CLE%TYPE,
        p_valeur         IN PARAMETRE.VALEUR%TYPE);

    -- Recalcul immédiat de mv_stats_globales (valide la transaction)
    PROCEDURE rafraichir_stats (p_utilisateur_id IN UTILISATEUR.ID%TYPE);

END pkg_admin;
/

CREATE OR REPLACE PACKAGE BODY pkg_admin AS

    -- le contrôle du rôle est fait dans la base : même si le backend
    -- oubliait de le vérifier, un étudiant ne pourrait rien modifier
    PROCEDURE verifier_admin (p_utilisateur_id IN UTILISATEUR.ID%TYPE) IS
        v_role UTILISATEUR.ROLE%TYPE;
    BEGIN
        SELECT ROLE INTO v_role FROM UTILISATEUR WHERE ID = p_utilisateur_id;
        IF v_role <> 'ADMIN' THEN
            RAISE_APPLICATION_ERROR(c_err_reserve_admin, 'Action réservée aux administrateurs');
        END IF;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(c_err_reserve_admin, 'Action réservée aux administrateurs');
    END verifier_admin;

    -- Objets invalides : la vue matérialisée est exclue, car Oracle la
    -- marque INVALID dès qu'une de ses tables change (elle est seulement
    -- périmée, et redevient VALID au prochain rafraîchissement).
    -- Tables de l'application : sans les tables internes de l'index
    -- vectoriel (VECTOR$...) ni celle de la vue matérialisée
    FUNCTION resume RETURN SYS_REFCURSOR IS
        v_curseur SYS_REFCURSOR;
    BEGIN
        OPEN v_curseur FOR
            SELECT (SELECT COUNT(*) FROM USER_TABLES t
                     WHERE t.TABLE_NAME NOT LIKE 'VECTOR$%'
                       AND NOT EXISTS (SELECT 1 FROM USER_MVIEWS m WHERE m.MVIEW_NAME = t.TABLE_NAME)) AS NB_TABLES,
                   (SELECT COUNT(*) FROM USER_OBJECTS WHERE OBJECT_TYPE = 'PACKAGE')      AS NB_PACKAGES,
                   (SELECT COUNT(*) FROM USER_OBJECTS WHERE OBJECT_TYPE = 'TRIGGER')      AS NB_TRIGGERS,
                   (SELECT COUNT(*) FROM USER_OBJECTS WHERE OBJECT_TYPE IN ('VIEW', 'MATERIALIZED VIEW')) AS NB_VUES,
                   (SELECT COUNT(*) FROM USER_OBJECTS WHERE STATUS <> 'VALID' AND OBJECT_TYPE <> 'MATERIALIZED VIEW')            AS NB_INVALIDES
              FROM DUAL;
        RETURN v_curseur;
    END resume;

    FUNCTION lister_tables RETURN SYS_REFCURSOR IS
        v_resultat t_tab_compte_table := t_tab_compte_table();
        v_nb       NUMBER;
        v_curseur  SYS_REFCURSOR;
    BEGIN
        FOR r IN (SELECT t.TABLE_NAME FROM USER_TABLES t
                   WHERE t.TABLE_NAME NOT LIKE 'VECTOR$%'
                     AND NOT EXISTS (SELECT 1 FROM USER_MVIEWS m WHERE m.MVIEW_NAME = t.TABLE_NAME)
                   ORDER BY t.TABLE_NAME) LOOP
            -- nom issu du dictionnaire, entre guillemets : pas d'injection
            EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM "' || r.TABLE_NAME || '"' INTO v_nb;
            v_resultat.EXTEND;
            v_resultat(v_resultat.LAST) := t_compte_table(r.TABLE_NAME, v_nb);
        END LOOP;
        OPEN v_curseur FOR
            SELECT TABLE_NOM, NB_LIGNES FROM TABLE(v_resultat) ORDER BY TABLE_NOM;
        RETURN v_curseur;
    END lister_tables;

    FUNCTION lister_objets RETURN SYS_REFCURSOR IS
        v_curseur SYS_REFCURSOR;
    BEGIN
        OPEN v_curseur FOR
            -- une vue matérialisée passe à INVALID dès que ses tables changent :
            -- ce n'est pas une erreur, son contenu est seulement à rafraîchir
            SELECT OBJECT_NAME AS NOM, OBJECT_TYPE AS TYPE,
                   CASE WHEN OBJECT_TYPE = 'MATERIALIZED VIEW' AND STATUS = 'INVALID'
                        THEN 'À RAFRAÎCHIR' ELSE STATUS END AS STATUT,
                   LAST_DDL_TIME AS DERNIERE_MODIF
              FROM USER_OBJECTS
             WHERE OBJECT_TYPE IN ('PACKAGE', 'PACKAGE BODY', 'TRIGGER', 'FUNCTION',
                                   'PROCEDURE', 'VIEW', 'MATERIALIZED VIEW', 'TYPE', 'JOB')
             ORDER BY OBJECT_TYPE, OBJECT_NAME;
        RETURN v_curseur;
    END lister_objets;

    FUNCTION journal (p_nb IN PLS_INTEGER DEFAULT 20) RETURN SYS_REFCURSOR IS
        v_curseur SYS_REFCURSOR;
    BEGIN
        OPEN v_curseur FOR
            SELECT ID, TABLE_NOM, OPERATION, UTILISATEUR, DATE_OP, DETAILS
              FROM JOURNAL_AUDIT
             ORDER BY DATE_OP DESC, ID DESC
             FETCH FIRST LEAST(GREATEST(NVL(p_nb, 20), 1), 200) ROWS ONLY;
        RETURN v_curseur;
    END journal;

    PROCEDURE modifier_parametre (
        p_utilisateur_id IN UTILISATEUR.ID%TYPE,
        p_cle            IN PARAMETRE.CLE%TYPE,
        p_valeur         IN PARAMETRE.VALEUR%TYPE)
    IS
        v_nombre NUMBER;
    BEGIN
        verifier_admin(p_utilisateur_id);
        IF TRIM(p_valeur) IS NULL THEN
            RAISE_APPLICATION_ERROR(c_err_valeur_invalide, 'Valeur vide pour ' || p_cle);
        END IF;
        -- contrôle des paramètres numériques
        IF p_cle IN ('taille_passage', 'questions_par_qcm', 'cartes_depuis_erreurs', 'rappel_quotidien') THEN
            v_nombre := TO_NUMBER(p_valeur DEFAULT NULL ON CONVERSION ERROR);
            IF v_nombre IS NULL
               OR (p_cle = 'taille_passage'    AND v_nombre NOT BETWEEN 100 AND 4000)
               OR (p_cle = 'questions_par_qcm' AND v_nombre NOT BETWEEN 1 AND 30)
               OR (p_cle IN ('cartes_depuis_erreurs', 'rappel_quotidien') AND v_nombre NOT IN (0, 1)) THEN
                RAISE_APPLICATION_ERROR(c_err_valeur_invalide,
                    'Valeur « ' || p_valeur || ' » invalide pour ' || p_cle);
            END IF;
        END IF;
        UPDATE PARAMETRE SET VALEUR = TRIM(p_valeur) WHERE CLE = p_cle;
        IF SQL%ROWCOUNT = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_inconnu, 'Paramètre inconnu : ' || p_cle);
        END IF;
    END modifier_parametre;

    PROCEDURE rafraichir_stats (p_utilisateur_id IN UTILISATEUR.ID%TYPE) IS
    BEGIN
        verifier_admin(p_utilisateur_id);
        DBMS_MVIEW.REFRESH('MV_STATS_GLOBALES', 'C');
    END rafraichir_stats;

END pkg_admin;
/

DECLARE
    v_nb PLS_INTEGER;
BEGIN
    FOR r IN (SELECT NAME, TYPE, LINE, TEXT FROM USER_ERRORS
               WHERE NAME IN ('PKG_ADMIN', 'TRG_PARAMETRE_MAJ', 'T_COMPTE_TABLE', 'T_TAB_COMPTE_TABLE')
               ORDER BY NAME, TYPE, SEQUENCE) LOOP
        DBMS_OUTPUT.PUT_LINE(r.NAME || ' ' || r.TYPE || ' ligne ' || r.LINE || ' : ' || r.TEXT);
    END LOOP;
    SELECT COUNT(*) INTO v_nb FROM USER_OBJECTS WHERE STATUS <> 'VALID' AND OBJECT_TYPE <> 'MATERIALIZED VIEW';
    IF v_nb > 0 THEN
        RAISE_APPLICATION_ERROR(-20099, v_nb || ' objet(s) invalide(s) dans le schéma');
    END IF;
END;
/

-- ---------------------------------------------------------------------
-- 6. Droits : le backend lit les paramètres et appelle pkg_admin
--    (le rôle ADMIN est vérifié dans le package)
-- ---------------------------------------------------------------------
GRANT SELECT ON v_parametres TO role_etudiant;
GRANT EXECUTE ON pkg_admin TO role_etudiant;
GRANT SELECT ON PARAMETRE TO role_admin;

-- ---------------------------------------------------------------------
-- 7. Tests (annulés par le ROLLBACK final)
-- ---------------------------------------------------------------------
PROMPT
PROMPT === Tests de 09_parametres.sql ===
DECLARE
    v_nb        PLS_INTEGER;
    v_texte     VARCHAR2(4000);
    v_date      TIMESTAMP;
    v_curseur   SYS_REFCURSOR;
    v_nom       VARCHAR2(128);
    v_lignes    NUMBER;
    v_n1 NUMBER; v_n2 NUMBER; v_n3 NUMBER; v_n4 NUMBER; v_n5 NUMBER;
    v_echecs    PLS_INTEGER := 0;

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
    SELECT COUNT(*) INTO v_nb FROM v_parametres;
    verifier(v_nb = 6, '6 paramètres par défaut');

    -- l'administrateur (ID 1) modifie la taille des passages
    SELECT DATE_MAJ INTO v_date FROM PARAMETRE WHERE CLE = 'taille_passage';
    DBMS_SESSION.SLEEP(1);
    pkg_admin.modifier_parametre(1, 'taille_passage', '600');
    SELECT VALEUR INTO v_texte FROM PARAMETRE WHERE CLE = 'taille_passage';
    verifier(v_texte = '600', 'modifier_parametre : valeur mise à jour par un ADMIN');
    SELECT COUNT(*) INTO v_nb FROM PARAMETRE WHERE CLE = 'taille_passage' AND DATE_MAJ > v_date;
    verifier(v_nb = 1, 'trg_parametre_maj : DATE_MAJ mise à jour');
    SELECT DETAILS INTO v_texte FROM JOURNAL_AUDIT
     WHERE TABLE_NOM = 'PARAMETRE' ORDER BY ID DESC FETCH FIRST 1 ROW ONLY;
    verifier(v_texte LIKE '%taille_passage%800%600%', 'trg_parametre_maj : trace dans JOURNAL_AUDIT');

    BEGIN
        pkg_admin.modifier_parametre(2, 'modele', 'autre');
        verifier(FALSE, 'modifier_parametre devait refuser un étudiant');
    EXCEPTION
        WHEN pkg_admin.e_reserve_admin THEN
            verifier(TRUE, 'modifier_parametre refusé à un étudiant (ORA-20050)');
    END;
    BEGIN
        pkg_admin.modifier_parametre(1, 'questions_par_qcm', 'beaucoup');
        verifier(FALSE, 'modifier_parametre devait refuser une valeur non numérique');
    EXCEPTION
        WHEN pkg_admin.e_valeur_invalide THEN
            verifier(TRUE, 'modifier_parametre refuse une valeur invalide (ORA-20052)');
    END;
    BEGIN
        pkg_admin.modifier_parametre(1, 'inexistant', '1');
        verifier(FALSE, 'modifier_parametre devait refuser une clé inconnue');
    EXCEPTION
        WHEN pkg_admin.e_parametre_inconnu THEN
            verifier(TRUE, 'modifier_parametre refuse une clé inconnue (ORA-20051)');
    END;

    -- écran Base de données
    v_curseur := pkg_admin.resume;
    FETCH v_curseur INTO v_n1, v_n2, v_n3, v_n4, v_n5;
    CLOSE v_curseur;
    verifier(v_n1 = 14 AND v_n2 >= 6 AND v_n3 = 7 AND v_n5 = 0,
             'resume : 14 tables, ' || v_n2 || ' packages, 7 triggers, 0 invalide');

    v_curseur := pkg_admin.lister_tables;
    v_nb := 0;
    LOOP
        FETCH v_curseur INTO v_nom, v_lignes;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
        IF v_nom = 'CHUNK' THEN
            SELECT COUNT(*) INTO v_n1 FROM CHUNK;
            verifier(v_lignes = v_n1, 'lister_tables : nombre exact de lignes de CHUNK (' || v_n1 || ')');
        END IF;
    END LOOP;
    CLOSE v_curseur;
    verifier(v_nb = 14, 'lister_tables : 14 tables listées');

    v_curseur := pkg_admin.journal(5);
    v_nb := 0;
    LOOP
        FETCH v_curseur INTO v_n1, v_nom, v_texte, v_texte, v_date, v_texte;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
    END LOOP;
    CLOSE v_curseur;
    verifier(v_nb BETWEEN 1 AND 5, 'journal(5) : au plus 5 lignes');

    ROLLBACK;
    SELECT VALEUR INTO v_texte FROM PARAMETRE WHERE CLE = 'taille_passage';
    verifier(v_texte = '800', 'ROLLBACK final : paramètres intacts');

    IF v_echecs > 0 THEN
        RAISE_APPLICATION_ERROR(-20098, v_echecs || ' test(s) en échec');
    END IF;
END;
/
PROMPT === Fin de 09_parametres.sql ===
