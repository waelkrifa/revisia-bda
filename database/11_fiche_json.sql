-- =====================================================================
-- RevisIA - 11_fiche_json.sql
-- Fiches structurées : colonne FICHE.CONTENU_JSON de type JSON natif
-- (Oracle 23ai), validée par un schéma JSON, vue v_fiche_notions qui
-- éclate les notions avec JSON_TABLE, et package pkg_fiche.
-- À exécuter en REVISIA sur FREEPDB1, après 07 et 09. Relançable et
-- sans perte de données : les fiches existantes sont conservées, leur
-- CONTENU_JSON reste NULL (anciennes fiches au format Markdown).
--
-- Codes d'erreur métier de ce package :
--   -20001  document inexistant (même code que pkg_document)
--   -20005  paramètre invalide (même code que pkg_document)
--   -20060  fiche JSON non conforme au schéma
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200

-- ---------------------------------------------------------------------
-- 1. Colonne CONTENU_JSON
--    Type JSON natif plutôt qu'un CLOB : Oracle stocke le document en
--    binaire (OSON), le vérifie à l'écriture et le lit sans le re-parser.
--    CONTENU (CLOB) est gardé : anciennes fiches Markdown, et version
--    Markdown des nouvelles fiches pour les écrans qui l'affichent.
--    ALTER TABLE ... ADD n'a pas de IF NOT EXISTS pour une colonne : on
--    interroge le dictionnaire pour rester relançable.
-- ---------------------------------------------------------------------
DECLARE
    v_nb PLS_INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM USER_TAB_COLUMNS
     WHERE TABLE_NAME = 'FICHE' AND COLUMN_NAME = 'CONTENU_JSON';
    IF v_nb = 0 THEN
        EXECUTE IMMEDIATE 'ALTER TABLE FICHE ADD (CONTENU_JSON JSON)';
        DBMS_OUTPUT.PUT_LINE('Colonne FICHE.CONTENU_JSON ajoutée');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM USER_CONSTRAINTS
     WHERE TABLE_NAME = 'FICHE' AND CONSTRAINT_NAME = 'CK_FICHE_JSON';
    IF v_nb > 0 THEN
        EXECUTE IMMEDIATE 'ALTER TABLE FICHE DROP CONSTRAINT ck_fiche_json';
    END IF;
END;
/

-- ---------------------------------------------------------------------
-- 2. Contrainte de validation par schéma JSON (IS JSON VALIDATE, 23ai)
--    Le type JSON garantit déjà un JSON bien formé. Le schéma ajoute la
--    structure de la fiche : champs obligatoires, page entière >= 1 sur
--    chaque élément cité, 5 phrases « à retenir » au plus. La même règle
--    est vérifiée côté backend par Pydantic, mais c'est la base qui a le
--    dernier mot : une fiche mal formée ne peut pas être enregistrée.
--    NULL passe la contrainte (anciennes fiches).
-- ---------------------------------------------------------------------
ALTER TABLE FICHE ADD CONSTRAINT ck_fiche_json CHECK (CONTENU_JSON IS JSON VALIDATE '{
  "type": "object",
  "required": ["titre", "resume", "objectifs", "notions", "sections", "pieges", "a_retenir", "mini_quiz"],
  "properties": {
    "titre":      {"type": "string", "minLength": 1, "maxLength": 255},
    "sous_titre": {"type": ["string", "null"]},
    "resume":     {"type": "string", "minLength": 1},
    "objectifs":  {"type": "array", "items": {"type": "string"}},
    "notions": {"type": "array", "items": {"type": "object",
        "required": ["terme", "definition", "page"],
        "properties": {"terme": {"type": "string", "minLength": 1},
                       "definition": {"type": "string"},
                       "page": {"type": "integer", "minimum": 1}}}},
    "sections": {"type": "array", "items": {"type": "object",
        "required": ["titre", "points"],
        "properties": {"titre": {"type": "string"},
                       "points": {"type": "array", "items": {"type": "object",
                           "required": ["texte", "page"],
                           "properties": {"texte": {"type": "string"},
                                          "page": {"type": "integer", "minimum": 1}}}}}}},
    "comparaison": {"type": ["object", "null"]},
    "exemple":     {"type": ["object", "null"]},
    "pieges": {"type": "array", "items": {"type": "object",
        "required": ["texte", "page"],
        "properties": {"texte": {"type": "string"},
                       "page": {"type": "integer", "minimum": 1}}}},
    "a_retenir": {"type": "array", "maxItems": 5, "items": {"type": "string"}},
    "mini_quiz": {"type": "array", "items": {"type": "object",
        "required": ["question", "reponse"]}}
  }
}');

COMMENT ON COLUMN FICHE.CONTENU_JSON IS 'Fiche structurée (titre, résumé, notions, sections...) validée par ck_fiche_json. NULL pour les anciennes fiches Markdown';

-- ---------------------------------------------------------------------
-- 3. Vues
--    v_fiches est redéfinie (créée en 07) avec le JSON, la matière et le
--    format. CREATE OR REPLACE garde les droits déjà accordés.
--    v_fiche_notions : une ligne par notion. JSON_TABLE transforme le
--    tableau $.notions[*] en lignes relationnelles, FOR ORDINALITY donne
--    le rang de la notion dans la fiche. Les anciennes fiches (JSON NULL)
--    ne produisent aucune ligne.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_fiches AS
SELECT f.ID AS FICHE_ID, f.DOCUMENT_ID, m.UTILISATEUR_ID,
       d.TITRE AS DOCUMENT, m.NOM AS MATIERE, f.TITRE, f.CONTENU,
       f.CONTENU_JSON,
       CASE WHEN f.CONTENU_JSON IS NULL THEN 'MARKDOWN' ELSE 'JSON' END AS FORMAT,
       f.DATE_GENERATION
  FROM FICHE f
  JOIN DOCUMENT d ON d.ID = f.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID;

CREATE OR REPLACE VIEW v_fiche_notions AS
SELECT f.ID AS FICHE_ID, f.DOCUMENT_ID, m.UTILISATEUR_ID,
       n.RANG, n.TERME, n.DEFINITION, n.NUM_PAGE
  FROM FICHE f
  JOIN DOCUMENT d ON d.ID = f.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID
 CROSS JOIN JSON_TABLE(f.CONTENU_JSON, '$.notions[*]'
        COLUMNS (
            RANG        FOR ORDINALITY,
            TERME       VARCHAR2(200 CHAR)  PATH '$.terme',
            DEFINITION  VARCHAR2(4000 CHAR) PATH '$.definition',
            NUM_PAGE    NUMBER              PATH '$.page'
        )) n;

-- ---------------------------------------------------------------------
-- 4. Package pkg_fiche
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_fiche AS

    c_err_document_inexistant CONSTANT PLS_INTEGER := -20001;
    c_err_parametre_invalide  CONSTANT PLS_INTEGER := -20005;
    c_err_schema_json         CONSTANT PLS_INTEGER := -20060;

    e_parametre_invalide EXCEPTION;
    e_schema_json        EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_parametre_invalide, -20005);
    PRAGMA EXCEPTION_INIT(e_schema_json,        -20060);

    -- Enregistre une fiche structurée. Le titre est lu dans le JSON
    -- (JSON_VALUE), le Markdown sert de version texte. Le JSON arrive en
    -- texte (CLOB, ce que le mode thin lie le plus simplement) et est
    -- converti en type JSON par la fonction JSON().
    -- trg_doc_statut_fiche refuse la fiche si le document n'est pas INDEXE.
    PROCEDURE enregistrer_fiche_json (
        p_document_id IN  FICHE.DOCUMENT_ID%TYPE,
        p_json        IN  CLOB,
        p_markdown    IN  FICHE.CONTENU%TYPE,
        p_id          OUT FICHE.ID%TYPE);

    -- Nombre de notions d'une fiche (0 pour une ancienne fiche)
    FUNCTION nb_notions (p_fiche_id IN FICHE.ID%TYPE) RETURN PLS_INTEGER;

END pkg_fiche;
/

CREATE OR REPLACE PACKAGE BODY pkg_fiche AS

    PROCEDURE enregistrer_fiche_json (
        p_document_id IN  FICHE.DOCUMENT_ID%TYPE,
        p_json        IN  CLOB,
        p_markdown    IN  FICHE.CONTENU%TYPE,
        p_id          OUT FICHE.ID%TYPE)
    IS
        v_id     DOCUMENT.ID%TYPE;
        v_titre  FICHE.TITRE%TYPE;
        e_schema EXCEPTION;
        PRAGMA EXCEPTION_INIT(e_schema, -40875);   -- JSON schema validation error
        e_check  EXCEPTION;
        PRAGMA EXCEPTION_INIT(e_check, -2290);     -- contrainte CHECK violée
    BEGIN
        IF p_markdown IS NULL OR DBMS_LOB.GETLENGTH(p_markdown) = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide, 'La version Markdown de la fiche est vide');
        END IF;
        -- IS JSON et JSON_VALUE ... TRUNCATE sont des opérateurs SQL : ils
        -- passent par un SELECT sur DUAL (PLS-00185 en expression PL/SQL)
        SELECT CASE WHEN p_json IS JSON THEN
                   TRIM(JSON_VALUE(p_json, '$.titre' RETURNING VARCHAR2(255 CHAR) TRUNCATE NULL ON ERROR))
               END
          INTO v_titre
          FROM DUAL;
        IF p_json IS NULL OR v_titre IS NULL THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'La fiche doit être un JSON valide avec un titre');
        END IF;

        -- même verrou que pkg_document : le document ne peut pas être
        -- supprimé pendant l'enregistrement
        BEGIN
            SELECT ID INTO v_id FROM DOCUMENT WHERE ID = p_document_id FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(c_err_document_inexistant,
                    'Document ' || p_document_id || ' inexistant');
        END;

        INSERT INTO FICHE (DOCUMENT_ID, TITRE, CONTENU, CONTENU_JSON)
        VALUES (p_document_id, v_titre, p_markdown, JSON(p_json))
        RETURNING ID INTO p_id;
    EXCEPTION
        WHEN e_schema OR e_check THEN
            RAISE_APPLICATION_ERROR(c_err_schema_json,
                'Fiche JSON non conforme au schéma (ck_fiche_json) : ' || SQLERRM);
    END enregistrer_fiche_json;

    FUNCTION nb_notions (p_fiche_id IN FICHE.ID%TYPE) RETURN PLS_INTEGER IS
        v_nb PLS_INTEGER;
    BEGIN
        SELECT NVL(JSON_VALUE(CONTENU_JSON, '$.notions.size()' RETURNING NUMBER), 0)
          INTO v_nb
          FROM FICHE WHERE ID = p_fiche_id;
        RETURN v_nb;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN RETURN 0;
    END nb_notions;

END pkg_fiche;
/

-- L'ALTER TABLE invalide les objets qui dépendent de FICHE (v_documents,
-- mv_stats_globales). On recompile les objets invalides, puis on
-- recalcule la vue matérialisée pour qu'elle redevienne valide.
BEGIN
    DBMS_UTILITY.COMPILE_SCHEMA(schema => USER, compile_all => FALSE);
    DBMS_MVIEW.REFRESH('MV_STATS_GLOBALES', 'C');
END;
/

DECLARE
    v_nb PLS_INTEGER;
BEGIN
    FOR r IN (SELECT NAME, TYPE, LINE, TEXT FROM USER_ERRORS
               WHERE NAME = 'PKG_FICHE' ORDER BY TYPE, SEQUENCE) LOOP
        DBMS_OUTPUT.PUT_LINE(r.NAME || ' ' || r.TYPE || ' ligne ' || r.LINE || ' : ' || r.TEXT);
    END LOOP;
    SELECT COUNT(*) INTO v_nb FROM USER_OBJECTS
     WHERE STATUS <> 'VALID' AND OBJECT_TYPE <> 'MATERIALIZED VIEW';
    IF v_nb > 0 THEN
        RAISE_APPLICATION_ERROR(-20099, v_nb || ' objet(s) invalide(s) dans le schéma');
    END IF;
END;
/

-- ---------------------------------------------------------------------
-- 5. Droits du compte applicatif (role_etudiant, créé en 07)
-- ---------------------------------------------------------------------
GRANT EXECUTE ON pkg_fiche       TO role_etudiant;
GRANT SELECT  ON v_fiches        TO role_etudiant;
GRANT SELECT  ON v_fiche_notions TO role_etudiant;

-- ---------------------------------------------------------------------
-- 6. Tests unitaires (annulés par ROLLBACK)
-- ---------------------------------------------------------------------
DECLARE
    v_echecs PLS_INTEGER := 0;
    v_fiche  FICHE.ID%TYPE;
    v_nb     PLS_INTEGER;
    v_texte  VARCHAR2(4000);
    v_doc    DOCUMENT.ID%TYPE;
    c_json   CONSTANT VARCHAR2(4000) := '{"titre":"Fiche JSON de test","sous_titre":null,'
        || '"resume":"Les formes normales évitent la redondance.",'
        || '"objectifs":["Reconnaître la 3FN"],'
        || '"notions":[{"terme":"1FN","definition":"Attributs atomiques","page":1},'
        || '{"terme":"3FN","definition":"Pas de dépendance transitive","page":3}],'
        || '"sections":[{"titre":"Formes normales","points":[{"texte":"La 2FN interdit les dépendances partielles","page":2}]}],'
        || '"comparaison":null,"exemple":null,'
        || '"pieges":[{"texte":"Confondre 2FN et 3FN","page":3}],'
        || '"a_retenir":["Une table en 3FN est en 2FN"],'
        || '"mini_quiz":[{"question":"Que garantit la 1FN ?","reponse":"Des attributs atomiques"}]}';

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
    DBMS_OUTPUT.PUT_LINE('--- Tests de pkg_fiche');
    -- document indexé quelconque (les données de test en contiennent)
    SELECT MIN(ID) INTO v_doc FROM DOCUMENT WHERE STATUT = 'INDEXE';

    -- 1. fiche valide : titre lu dans le JSON
    pkg_fiche.enregistrer_fiche_json(v_doc, c_json, '# Fiche JSON de test', v_fiche);
    SELECT TITRE INTO v_texte FROM FICHE WHERE ID = v_fiche;
    verifier(v_texte = 'Fiche JSON de test', 'enregistrer_fiche_json lit le titre avec JSON_VALUE');

    -- 2. v_fiche_notions éclate les notions avec JSON_TABLE
    SELECT COUNT(*) INTO v_nb FROM v_fiche_notions WHERE FICHE_ID = v_fiche;
    verifier(v_nb = 2, 'v_fiche_notions renvoie 2 notions (JSON_TABLE)');
    SELECT TERME || '/' || NUM_PAGE INTO v_texte FROM v_fiche_notions WHERE FICHE_ID = v_fiche AND RANG = 2;
    verifier(v_texte = '3FN/3', 'la 2e notion est 3FN, page 3 (FOR ORDINALITY)');
    verifier(pkg_fiche.nb_notions(v_fiche) = 2, 'nb_notions = 2 ($.notions.size())');

    -- 3. le format est calculé par v_fiches
    SELECT FORMAT INTO v_texte FROM v_fiches WHERE FICHE_ID = v_fiche;
    verifier(v_texte = 'JSON', 'v_fiches indique le format JSON');

    -- 4. JSON mal formé
    BEGIN
        pkg_fiche.enregistrer_fiche_json(v_doc, '{"titre": "x",', 'x', v_fiche);
        verifier(FALSE, 'un JSON mal formé devait être refusé');
    EXCEPTION
        WHEN pkg_fiche.e_parametre_invalide THEN
            verifier(TRUE, 'JSON mal formé refusé (ORA-20005)');
    END;

    -- 5. JSON bien formé mais hors schéma : page 0 sur une notion
    BEGIN
        pkg_fiche.enregistrer_fiche_json(v_doc, REPLACE(c_json, '"page":1', '"page":0'), 'x', v_fiche);
        verifier(FALSE, 'une page 0 devait être refusée par le schéma');
    EXCEPTION
        WHEN pkg_fiche.e_schema_json THEN
            verifier(TRUE, 'page 0 refusée par ck_fiche_json (ORA-20060)');
    END;

    -- 6. plus de 5 phrases « à retenir »
    BEGIN
        pkg_fiche.enregistrer_fiche_json(v_doc,
            REPLACE(c_json, '"a_retenir":["Une table en 3FN est en 2FN"]', '"a_retenir":["a","b","c","d","e","f"]'),
            'x', v_fiche);
        verifier(FALSE, '6 phrases à retenir devaient être refusées');
    EXCEPTION
        WHEN pkg_fiche.e_schema_json THEN
            verifier(TRUE, 'plus de 5 phrases à retenir refusées (maxItems)');
    END;

    -- 7. le schéma s'applique aussi à un INSERT direct (hors package)
    BEGIN
        INSERT INTO FICHE (DOCUMENT_ID, TITRE, CONTENU, CONTENU_JSON)
        VALUES (v_doc, 'x', 'x', JSON('{"titre":"x"}'));
        verifier(FALSE, 'un INSERT direct sans les champs obligatoires devait échouer');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE IN (-40875, -2290), 'INSERT direct hors schéma refusé (' || SQLCODE || ')');
    END;

    -- 8. document non indexé : trg_doc_statut_fiche s'applique toujours
    pkg_document.ajouter_document(1, 'Test : fiche JSON', 'MD', 1, v_doc);
    BEGIN
        pkg_fiche.enregistrer_fiche_json(v_doc, c_json, 'x', v_fiche);
        verifier(FALSE, 'une fiche sur un document EN_ATTENTE devait être refusée');
    EXCEPTION
        WHEN OTHERS THEN
            verifier(SQLCODE = -20010, 'fiche refusée sur un document non indexé (ORA-20010)');
    END;

    ROLLBACK;
    IF v_echecs > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, v_echecs || ' test(s) en échec');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Tous les tests de pkg_fiche sont passés.');
END;
/
