-- =====================================================================
-- RevisIA - 00_creer_utilisateur.sql
-- Exécuté automatiquement par le conteneur Docker (en tant que SYS)
-- lors de la PREMIÈRE création de la base.
-- L'utilisateur REVISIA est déjà créé par l'image (variable APP_USER) ;
-- ce script lui donne les privilèges nécessaires au projet.
-- =====================================================================

ALTER SESSION SET CONTAINER = FREEPDB1;

GRANT CREATE SESSION,
      CREATE TABLE,
      CREATE VIEW,
      CREATE MATERIALIZED VIEW,
      CREATE PROCEDURE,
      CREATE TRIGGER,
      CREATE SEQUENCE,
      CREATE TYPE,
      CREATE SYNONYM,
      CREATE JOB,
      CREATE ROLE,
      CREATE USER,
      ALTER USER,
      DROP USER
TO REVISIA WITH ADMIN OPTION;

-- REVISIA pourra créer REVISIA_APP (phase 2.4) et lui accorder des rôles
GRANT GRANT ANY ROLE TO REVISIA;

ALTER USER REVISIA QUOTA UNLIMITED ON USERS;
ALTER USER REVISIA DEFAULT TABLESPACE USERS;

-- Lecture du dictionnaire pour l'écran « Base de données »
GRANT SELECT ANY DICTIONARY TO REVISIA;

-- Pour DBMS_OUTPUT et les tests
GRANT EXECUTE ON SYS.DBMS_LOCK TO REVISIA;
