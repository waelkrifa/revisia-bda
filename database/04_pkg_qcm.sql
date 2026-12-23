-- =====================================================================
-- RevisIA - 04_pkg_qcm.sql
-- Package pkg_qcm : création des QCM et passage d'une tentative.
-- À exécuter en REVISIA sur FREEPDB1, après 03. Relançable.
--
-- Dépendance : terminer_tentative appelle pkg_revision, créé par
-- 05_pkg_revision.sql. À la première installation, le corps de pkg_qcm
-- est donc créé avec une erreur de compilation (SQL*Plus affiche
-- « Package Body created with compilation errors »), puis 05 le
-- recompile une fois pkg_revision créé. C'est le mécanisme normal
-- d'Oracle : un objet dont une dépendance manque reste INVALID et
-- redevient VALID à la recompilation. Les tests de pkg_qcm sont pour
-- cette raison à la fin de 05_pkg_revision.sql.
--
-- Codes d'erreur métier de ce package :
--   -20020  QCM inexistant
--   -20021  document inexistant
--   -20022  la question n'a pas exactement une bonne réponse
--   -20023  paramètre invalide
--   -20024  QCM complet (nombre de questions prévu atteint)
--   -20025  QCM sans question
--   -20026  tentative inexistante ou déjà terminée
--   -20027  la question n'appartient pas au QCM de la tentative
--   -20028  le choix n'appartient pas à la question
--   -20029  utilisateur inexistant
-- Pas de COMMIT dans les procédures : l'appelant valide la transaction.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200

CREATE OR REPLACE PACKAGE pkg_qcm AS

    c_err_qcm_inexistant        CONSTANT PLS_INTEGER := -20020;
    c_err_document_inexistant   CONSTANT PLS_INTEGER := -20021;
    c_err_bonne_reponse         CONSTANT PLS_INTEGER := -20022;
    c_err_parametre_invalide    CONSTANT PLS_INTEGER := -20023;
    c_err_qcm_complet           CONSTANT PLS_INTEGER := -20024;
    c_err_qcm_vide              CONSTANT PLS_INTEGER := -20025;
    c_err_tentative_fermee      CONSTANT PLS_INTEGER := -20026;
    c_err_question_hors_qcm     CONSTANT PLS_INTEGER := -20027;
    c_err_choix_hors_question   CONSTANT PLS_INTEGER := -20028;
    c_err_utilisateur_inconnu   CONSTANT PLS_INTEGER := -20029;

    e_qcm_inexistant       EXCEPTION;
    e_document_inexistant  EXCEPTION;
    e_bonne_reponse        EXCEPTION;
    e_parametre_invalide   EXCEPTION;
    e_qcm_complet          EXCEPTION;
    e_qcm_vide             EXCEPTION;
    e_tentative_fermee     EXCEPTION;
    e_question_hors_qcm    EXCEPTION;
    e_choix_hors_question  EXCEPTION;
    e_utilisateur_inconnu  EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_qcm_inexistant,       -20020);
    PRAGMA EXCEPTION_INIT(e_document_inexistant,  -20021);
    PRAGMA EXCEPTION_INIT(e_bonne_reponse,        -20022);
    PRAGMA EXCEPTION_INIT(e_parametre_invalide,   -20023);
    PRAGMA EXCEPTION_INIT(e_qcm_complet,          -20024);
    PRAGMA EXCEPTION_INIT(e_qcm_vide,             -20025);
    PRAGMA EXCEPTION_INIT(e_tentative_fermee,     -20026);
    PRAGMA EXCEPTION_INIT(e_question_hors_qcm,    -20027);
    PRAGMA EXCEPTION_INIT(e_choix_hors_question,  -20028);
    PRAGMA EXCEPTION_INIT(e_utilisateur_inconnu,  -20029);

    -- Choix d'une question : libellés et indicateurs 0/1 de bonne réponse,
    -- indexés de 1 à n (tableaux associatifs liables depuis Python)
    TYPE t_libelles    IS TABLE OF VARCHAR2(500) INDEX BY PLS_INTEGER;
    TYPE t_indicateurs IS TABLE OF NUMBER        INDEX BY PLS_INTEGER;

    PROCEDURE creer_qcm (
        p_document_id   IN  QCM.DOCUMENT_ID%TYPE,
        p_titre         IN  QCM.TITRE%TYPE,
        p_nb_questions  IN  QCM.NB_QUESTIONS%TYPE,
        p_difficulte    IN  QCM.DIFFICULTE%TYPE,
        p_id            OUT QCM.ID%TYPE);

    -- Ajoute une question et ses choix ; exactement un choix correct
    PROCEDURE ajouter_question (
        p_qcm_id           IN  QUESTION.QCM_ID%TYPE,
        p_enonce           IN  QUESTION.ENONCE%TYPE,
        p_explication      IN  QUESTION.EXPLICATION%TYPE,
        p_chunk_source_id  IN  QUESTION.CHUNK_SOURCE_ID%TYPE,
        p_libelles         IN  t_libelles,
        p_corrects         IN  t_indicateurs,
        p_id               OUT QUESTION.ID%TYPE);

    PROCEDURE demarrer_tentative (
        p_qcm_id          IN  TENTATIVE.QCM_ID%TYPE,
        p_utilisateur_id  IN  TENTATIVE.UTILISATEUR_ID%TYPE,
        p_id              OUT TENTATIVE.ID%TYPE);

    -- Enregistre (ou remplace) la réponse à une question et indique si
    -- elle est juste
    PROCEDURE enregistrer_reponse (
        p_tentative_id  IN  REPONSE.TENTATIVE_ID%TYPE,
        p_question_id   IN  REPONSE.QUESTION_ID%TYPE,
        p_choix_id      IN  REPONSE.CHOIX_ID%TYPE,
        p_est_juste     OUT REPONSE.EST_JUSTE%TYPE);

    -- Calcule le score final en %, passe la tentative à TERMINEE et crée
    -- les cartes de révision des questions ratées ou sans réponse
    PROCEDURE terminer_tentative (
        p_tentative_id  IN  TENTATIVE.ID%TYPE,
        p_score         OUT TENTATIVE.SCORE%TYPE,
        p_nb_cartes     OUT PLS_INTEGER);

END pkg_qcm;
/

CREATE OR REPLACE PACKAGE BODY pkg_qcm AS

    -- -----------------------------------------------------------------
    -- Verrouille une tentative EN_COURS et renvoie son QCM. Le verrou
    -- (FOR UPDATE) empêche deux appels simultanés de terminer la même
    -- tentative ou d'y répondre pendant sa clôture.
    -- -----------------------------------------------------------------
    FUNCTION verrouiller_tentative (p_tentative_id IN TENTATIVE.ID%TYPE)
        RETURN TENTATIVE.QCM_ID%TYPE
    IS
        v_qcm_id TENTATIVE.QCM_ID%TYPE;
    BEGIN
        SELECT QCM_ID INTO v_qcm_id
          FROM TENTATIVE
         WHERE ID = p_tentative_id
           AND STATUT = 'EN_COURS'
           FOR UPDATE;
        RETURN v_qcm_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(c_err_tentative_fermee,
                'Tentative ' || p_tentative_id || ' inexistante ou déjà terminée');
    END verrouiller_tentative;

    -- -----------------------------------------------------------------
    PROCEDURE creer_qcm (
        p_document_id   IN  QCM.DOCUMENT_ID%TYPE,
        p_titre         IN  QCM.TITRE%TYPE,
        p_nb_questions  IN  QCM.NB_QUESTIONS%TYPE,
        p_difficulte    IN  QCM.DIFFICULTE%TYPE,
        p_id            OUT QCM.ID%TYPE)
    IS
        v_nb PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v_nb FROM DOCUMENT WHERE ID = p_document_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_document_inexistant,
                'Document ' || p_document_id || ' inexistant');
        END IF;
        IF p_nb_questions IS NULL OR p_nb_questions NOT BETWEEN 1 AND 50 THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Le nombre de questions doit être compris entre 1 et 50');
        END IF;

        -- Le statut INDEXE du document est contrôlé par le trigger
        -- trg_doc_statut_qcm (06_triggers.sql), qui protège aussi les
        -- insertions faites hors de ce package.
        INSERT INTO QCM (DOCUMENT_ID, TITRE, NB_QUESTIONS, DIFFICULTE)
        VALUES (p_document_id, p_titre, p_nb_questions, NVL(UPPER(p_difficulte), 'MOYEN'))
        RETURNING ID INTO p_id;
    END creer_qcm;

    -- -----------------------------------------------------------------
    PROCEDURE ajouter_question (
        p_qcm_id           IN  QUESTION.QCM_ID%TYPE,
        p_enonce           IN  QUESTION.ENONCE%TYPE,
        p_explication      IN  QUESTION.EXPLICATION%TYPE,
        p_chunk_source_id  IN  QUESTION.CHUNK_SOURCE_ID%TYPE,
        p_libelles         IN  t_libelles,
        p_corrects         IN  t_indicateurs,
        p_id               OUT QUESTION.ID%TYPE)
    IS
        v_document_id   QCM.DOCUMENT_ID%TYPE;
        v_nb_prevu      QCM.NB_QUESTIONS%TYPE;
        v_nb_existant   PLS_INTEGER;
        v_nb_corrects   PLS_INTEGER := 0;
        v_doc_passage   CHUNK.DOCUMENT_ID%TYPE;
    BEGIN
        -- Verrou sur le QCM : deux ajouts simultanés ne peuvent pas
        -- dépasser ensemble le nombre de questions prévu
        BEGIN
            SELECT DOCUMENT_ID, NB_QUESTIONS INTO v_document_id, v_nb_prevu
              FROM QCM WHERE ID = p_qcm_id FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(c_err_qcm_inexistant, 'QCM ' || p_qcm_id || ' inexistant');
        END;

        SELECT COUNT(*) INTO v_nb_existant FROM QUESTION WHERE QCM_ID = p_qcm_id;
        IF v_nb_existant >= v_nb_prevu THEN
            RAISE_APPLICATION_ERROR(c_err_qcm_complet,
                'Le QCM ' || p_qcm_id || ' a déjà ses ' || v_nb_prevu || ' questions');
        END IF;

        -- Contrôle des choix : au moins 2, tableaux de même taille,
        -- indexés de 1 à n, et exactement une bonne réponse
        IF p_libelles.COUNT < 2 OR p_corrects.COUNT <> p_libelles.COUNT
           OR p_libelles.FIRST <> 1 OR p_libelles.LAST <> p_libelles.COUNT THEN
            RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                'Une question doit avoir au moins 2 choix, avec un indicateur de bonne réponse par choix');
        END IF;
        FOR i IN 1 .. p_corrects.COUNT LOOP
            IF NVL(p_corrects(i), -1) NOT IN (0, 1) THEN
                RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                    'L''indicateur du choix ' || i || ' doit valoir 0 ou 1');
            END IF;
            v_nb_corrects := v_nb_corrects + p_corrects(i);
        END LOOP;
        IF v_nb_corrects <> 1 THEN
            RAISE_APPLICATION_ERROR(c_err_bonne_reponse,
                'Une question doit avoir exactement une bonne réponse (' || v_nb_corrects || ' indiquée(s))');
        END IF;

        -- Le passage cité doit appartenir au document du QCM, sinon la
        -- citation de page serait fausse
        IF p_chunk_source_id IS NOT NULL THEN
            BEGIN
                SELECT DOCUMENT_ID INTO v_doc_passage FROM CHUNK WHERE ID = p_chunk_source_id;
            EXCEPTION
                WHEN NO_DATA_FOUND THEN v_doc_passage := NULL;
            END;
            IF v_doc_passage IS NULL OR v_doc_passage <> v_document_id THEN
                RAISE_APPLICATION_ERROR(c_err_parametre_invalide,
                    'Le passage ' || p_chunk_source_id || ' n''appartient pas au document du QCM');
            END IF;
        END IF;

        INSERT INTO QUESTION (QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID)
        VALUES (p_qcm_id, p_enonce, p_explication, p_chunk_source_id)
        RETURNING ID INTO p_id;

        FORALL i IN 1 .. p_libelles.COUNT
            INSERT INTO CHOIX (QUESTION_ID, LIBELLE, EST_CORRECT)
            VALUES (p_id, p_libelles(i), p_corrects(i));
    END ajouter_question;

    -- -----------------------------------------------------------------
    PROCEDURE demarrer_tentative (
        p_qcm_id          IN  TENTATIVE.QCM_ID%TYPE,
        p_utilisateur_id  IN  TENTATIVE.UTILISATEUR_ID%TYPE,
        p_id              OUT TENTATIVE.ID%TYPE)
    IS
        v_nb PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v_nb FROM QCM WHERE ID = p_qcm_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_qcm_inexistant, 'QCM ' || p_qcm_id || ' inexistant');
        END IF;
        SELECT COUNT(*) INTO v_nb FROM QUESTION WHERE QCM_ID = p_qcm_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_qcm_vide, 'Le QCM ' || p_qcm_id || ' n''a encore aucune question');
        END IF;
        SELECT COUNT(*) INTO v_nb FROM UTILISATEUR WHERE ID = p_utilisateur_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_utilisateur_inconnu, 'Utilisateur ' || p_utilisateur_id || ' inexistant');
        END IF;

        INSERT INTO TENTATIVE (QCM_ID, UTILISATEUR_ID)
        VALUES (p_qcm_id, p_utilisateur_id)
        RETURNING ID INTO p_id;
    END demarrer_tentative;

    -- -----------------------------------------------------------------
    PROCEDURE enregistrer_reponse (
        p_tentative_id  IN  REPONSE.TENTATIVE_ID%TYPE,
        p_question_id   IN  REPONSE.QUESTION_ID%TYPE,
        p_choix_id      IN  REPONSE.CHOIX_ID%TYPE,
        p_est_juste     OUT REPONSE.EST_JUSTE%TYPE)
    IS
        v_qcm_id  TENTATIVE.QCM_ID%TYPE;
        v_nb      PLS_INTEGER;
    BEGIN
        v_qcm_id := verrouiller_tentative(p_tentative_id);

        SELECT COUNT(*) INTO v_nb FROM QUESTION WHERE ID = p_question_id AND QCM_ID = v_qcm_id;
        IF v_nb = 0 THEN
            RAISE_APPLICATION_ERROR(c_err_question_hors_qcm,
                'La question ' || p_question_id || ' n''appartient pas au QCM de la tentative');
        END IF;

        BEGIN
            SELECT EST_CORRECT INTO p_est_juste
              FROM CHOIX
             WHERE ID = p_choix_id AND QUESTION_ID = p_question_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(c_err_choix_hors_question,
                    'Le choix ' || p_choix_id || ' n''appartient pas à la question ' || p_question_id);
        END;

        -- L'étudiant peut changer d'avis tant que la tentative est en
        -- cours : la réponse existante est remplacée (au plus une
        -- réponse par question, contrainte uq_reponse_question)
        UPDATE REPONSE
           SET CHOIX_ID = p_choix_id, EST_JUSTE = p_est_juste
         WHERE TENTATIVE_ID = p_tentative_id AND QUESTION_ID = p_question_id;
        IF SQL%ROWCOUNT = 0 THEN
            INSERT INTO REPONSE (TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE)
            VALUES (p_tentative_id, p_question_id, p_choix_id, p_est_juste);
        END IF;
    END enregistrer_reponse;

    -- -----------------------------------------------------------------
    PROCEDURE terminer_tentative (
        p_tentative_id  IN  TENTATIVE.ID%TYPE,
        p_score         OUT TENTATIVE.SCORE%TYPE,
        p_nb_cartes     OUT PLS_INTEGER)
    IS
        v_qcm_id        TENTATIVE.QCM_ID%TYPE;
        v_nb_questions  PLS_INTEGER;
        v_nb_justes     PLS_INTEGER;
    BEGIN
        v_qcm_id := verrouiller_tentative(p_tentative_id);

        -- Le score se calcule sur toutes les questions du QCM : une
        -- question sans réponse compte comme fausse
        SELECT COUNT(*) INTO v_nb_questions FROM QUESTION WHERE QCM_ID = v_qcm_id;
        SELECT NVL(SUM(EST_JUSTE), 0) INTO v_nb_justes
          FROM REPONSE WHERE TENTATIVE_ID = p_tentative_id;

        p_score := ROUND(100 * v_nb_justes / v_nb_questions, 2);

        UPDATE TENTATIVE
           SET SCORE = p_score, STATUT = 'TERMINEE'
         WHERE ID = p_tentative_id;

        -- Révision espacée : une carte par question ratée ou sans réponse
        pkg_revision.creer_cartes_depuis_erreurs(p_tentative_id, p_nb_cartes);
    END terminer_tentative;

END pkg_qcm;
/

-- ---------------------------------------------------------------------
-- Contrôle de compilation. La spécification doit toujours compiler. Le
-- corps peut être invalide seulement si pkg_revision n'existe pas encore
-- (première installation) : 05_pkg_revision.sql le recompilera.
-- ---------------------------------------------------------------------
SHOW ERRORS PACKAGE pkg_qcm
DECLARE
    v_err_spec   PLS_INTEGER;
    v_err_corps  PLS_INTEGER;
    v_revision   PLS_INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_err_spec  FROM USER_ERRORS WHERE NAME = 'PKG_QCM' AND TYPE = 'PACKAGE';
    SELECT COUNT(*) INTO v_err_corps FROM USER_ERRORS WHERE NAME = 'PKG_QCM' AND TYPE = 'PACKAGE BODY';
    SELECT COUNT(*) INTO v_revision  FROM USER_OBJECTS WHERE OBJECT_NAME = 'PKG_REVISION' AND OBJECT_TYPE = 'PACKAGE';

    IF v_err_spec > 0 OR (v_err_corps > 0 AND v_revision > 0) THEN
        RAISE_APPLICATION_ERROR(-20999, 'pkg_qcm ne compile pas : ' || (v_err_spec + v_err_corps) || ' erreur(s)');
    ELSIF v_err_corps > 0 THEN
        DBMS_OUTPUT.PUT_LINE('pkg_qcm : corps en attente de pkg_revision, recompilé par 05_pkg_revision.sql');
    ELSE
        DBMS_OUTPUT.PUT_LINE('pkg_qcm : spécification et corps compilés');
    END IF;
END;
/
