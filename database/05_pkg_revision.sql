-- =====================================================================
-- RevisIA - 05_pkg_revision.sql
-- Package pkg_revision (révision espacée SM-2), fonction f_taux_reussite,
-- recompilation de pkg_qcm et tests de pkg_qcm et pkg_revision.
-- À exécuter en REVISIA sur FREEPDB1, après 04. Relançable.
--
-- Codes d'erreur métier de ce package :
--   -20030  qualité de réponse hors de 0..5
--   -20031  carte de révision inexistante
--   -20032  tentative inexistante
-- Pas de COMMIT dans les procédures : l'appelant valide la transaction.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET SQLBLANKLINES ON
SET FEEDBACK OFF
SET LINESIZE 200

CREATE OR REPLACE PACKAGE pkg_revision AS

    c_err_qualite_invalide    CONSTANT PLS_INTEGER := -20030;
    c_err_carte_inexistante   CONSTANT PLS_INTEGER := -20031;
    c_err_tentative_inconnue  CONSTANT PLS_INTEGER := -20032;

    e_qualite_invalide    EXCEPTION;
    e_carte_inexistante   EXCEPTION;
    e_tentative_inconnue  EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_qualite_invalide,   -20030);
    PRAGMA EXCEPTION_INIT(e_carte_inexistante,  -20031);
    PRAGMA EXCEPTION_INIT(e_tentative_inconnue, -20032);

    -- Applique une révision de qualité p_qualite (0 à 5) à la carte :
    -- met à jour facilité, intervalle, répétitions et prochaine date
    PROCEDURE maj_carte_sm2 (
        p_carte_id  IN CARTE_REVISION.ID%TYPE,
        p_qualite   IN PLS_INTEGER);

    -- Intervalle (en jours) qu'obtiendrait la carte avec cette qualité,
    -- sans rien modifier : affiché sous les boutons Encore / Difficile /
    -- Bien / Facile de l'écran de révision
    FUNCTION simuler_intervalle (
        p_carte_id  IN CARTE_REVISION.ID%TYPE,
        p_qualite   IN PLS_INTEGER) RETURN PLS_INTEGER;

    -- Cartes dues aujourd'hui (ou en retard), les plus en retard d'abord
    FUNCTION cartes_du_jour (
        p_utilisateur_id IN UTILISATEUR.ID%TYPE) RETURN SYS_REFCURSOR;

    -- Crée (ou remet à zéro) une carte pour chaque question ratée ou
    -- sans réponse d'une tentative. Renvoie le nombre de cartes touchées.
    PROCEDURE creer_cartes_depuis_erreurs (
        p_tentative_id  IN  TENTATIVE.ID%TYPE,
        p_nb_cartes     OUT PLS_INTEGER);

END pkg_revision;
/

CREATE OR REPLACE PACKAGE BODY pkg_revision AS

    -- -----------------------------------------------------------------
    -- Algorithme SM-2 (P. Wozniak, SuperMemo 2, 1987), cœur du calcul.
    -- Procédure privée, partagée par maj_carte_sm2 et simuler_intervalle
    -- pour que l'aperçu et la mise à jour réelle ne divergent jamais.
    -- Entrées/sorties : facilité EF, intervalle I (jours), répétitions n.
    -- -----------------------------------------------------------------
    PROCEDURE calculer_sm2 (
        p_qualite      IN     PLS_INTEGER,
        p_facilite     IN OUT CARTE_REVISION.FACILITE%TYPE,
        p_intervalle   IN OUT CARTE_REVISION.INTERVALLE_JOURS%TYPE,
        p_repetitions  IN OUT CARTE_REVISION.REPETITIONS%TYPE)
    IS
    BEGIN
        -- La qualité q note le rappel : 0 = trou noir, 3 = correct avec
        -- difficulté, 5 = parfait. RevisIA envoie 1, 3, 4 ou 5.
        IF p_qualite IS NULL OR p_qualite NOT BETWEEN 0 AND 5 THEN
            RAISE_APPLICATION_ERROR(c_err_qualite_invalide,
                'La qualité doit être comprise entre 0 et 5 (reçu : ' || p_qualite || ')');
        END IF;

        IF p_qualite >= 3 THEN
            -- Réponse réussie (q >= 3) : l'intervalle s'allonge
            IF p_repetitions = 0 THEN
                p_intervalle := 1;                                  -- I(1) = 1 jour
            ELSIF p_repetitions = 1 THEN
                p_intervalle := 6;                                  -- I(2) = 6 jours
            ELSE
                p_intervalle := ROUND(p_intervalle * p_facilite);   -- I(n) = I(n-1) x EF
            END IF;
            p_repetitions := p_repetitions + 1;                     -- une réussite de plus
        ELSE
            -- Réponse ratée (q < 3) : on recommence la série depuis le
            -- début (n = 0, I = 1 jour) sans remettre EF à sa valeur
            -- initiale : la carte garde sa difficulté apprise.
            p_repetitions := 0;
            p_intervalle  := 1;
        END IF;

        -- Mise à jour de la facilité après chaque révision, réussie ou non :
        -- EF' = EF + (0,1 - (5 - q) x (0,08 + (5 - q) x 0,02))
        -- q = 5 : +0,10   q = 4 : +0,00   q = 3 : -0,14
        -- q = 2 : -0,32   q = 1 : -0,54   q = 0 : -0,80
        p_facilite := ROUND(p_facilite
                      + (0.1 - (5 - p_qualite) * (0.08 + (5 - p_qualite) * 0.02)), 2);

        -- Plancher de 1,3 : en dessous, les intervalles n'augmenteraient
        -- presque plus et la carte reviendrait sans cesse (c'est aussi la
        -- contrainte ck_carte_facilite de la table)
        IF p_facilite < 1.3 THEN
            p_facilite := 1.3;
        END IF;

        -- Remarque : SM-2 prévoit aussi de reproposer le jour même les
        -- cartes notées moins de 4. RevisIA le gère dans l'interface
        -- (session de révision), pas dans l'état persistant de la carte.
    END calculer_sm2;

    -- -----------------------------------------------------------------
    PROCEDURE maj_carte_sm2 (
        p_carte_id  IN CARTE_REVISION.ID%TYPE,
        p_qualite   IN PLS_INTEGER)
    IS
        v_facilite     CARTE_REVISION.FACILITE%TYPE;
        v_intervalle   CARTE_REVISION.INTERVALLE_JOURS%TYPE;
        v_repetitions  CARTE_REVISION.REPETITIONS%TYPE;
    BEGIN
        BEGIN
            SELECT FACILITE, INTERVALLE_JOURS, REPETITIONS
              INTO v_facilite, v_intervalle, v_repetitions
              FROM CARTE_REVISION
             WHERE ID = p_carte_id
               FOR UPDATE;   -- deux onglets ouverts ne révisent pas la carte en même temps
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(c_err_carte_inexistante,
                    'Carte de révision ' || p_carte_id || ' inexistante');
        END;

        calculer_sm2(p_qualite, v_facilite, v_intervalle, v_repetitions);

        UPDATE CARTE_REVISION
           SET FACILITE         = v_facilite,
               INTERVALLE_JOURS = v_intervalle,
               REPETITIONS      = v_repetitions,
               PROCHAINE_DATE   = TRUNC(SYSDATE) + v_intervalle
         WHERE ID = p_carte_id;

        -- trace de la révision pour les statistiques (7 jours, série)
        INSERT INTO HISTORIQUE_REVISION (CARTE_ID, QUALITE, INTERVALLE_JOURS)
        VALUES (p_carte_id, p_qualite, v_intervalle);
    END maj_carte_sm2;

    -- -----------------------------------------------------------------
    FUNCTION simuler_intervalle (
        p_carte_id  IN CARTE_REVISION.ID%TYPE,
        p_qualite   IN PLS_INTEGER) RETURN PLS_INTEGER
    IS
        v_facilite     CARTE_REVISION.FACILITE%TYPE;
        v_intervalle   CARTE_REVISION.INTERVALLE_JOURS%TYPE;
        v_repetitions  CARTE_REVISION.REPETITIONS%TYPE;
    BEGIN
        SELECT FACILITE, INTERVALLE_JOURS, REPETITIONS
          INTO v_facilite, v_intervalle, v_repetitions
          FROM CARTE_REVISION
         WHERE ID = p_carte_id;

        calculer_sm2(p_qualite, v_facilite, v_intervalle, v_repetitions);
        RETURN v_intervalle;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(c_err_carte_inexistante,
                'Carte de révision ' || p_carte_id || ' inexistante');
    END simuler_intervalle;

    -- -----------------------------------------------------------------
    FUNCTION cartes_du_jour (
        p_utilisateur_id IN UTILISATEUR.ID%TYPE) RETURN SYS_REFCURSOR
    IS
        v_curseur SYS_REFCURSOR;
    BEGIN
        -- Un SYS_REFCURSOR se lit directement depuis Python
        -- (cursor.callfunc(..., oracledb.DB_TYPE_CURSOR)) : le backend
        -- n'écrit aucune requête, il parcourt le résultat.
        OPEN v_curseur FOR
            SELECT c.ID                AS CARTE_ID,
                   c.QUESTION_ID,
                   q.ENONCE,
                   q.EXPLICATION,
                   ch.LIBELLE          AS BONNE_REPONSE,
                   m.NOM               AS MATIERE,
                   m.COULEUR,
                   d.TITRE             AS DOCUMENT,
                   k.NUM_PAGE,
                   c.FACILITE,
                   c.INTERVALLE_JOURS,
                   c.REPETITIONS,
                   c.PROCHAINE_DATE,
                   TRUNC(SYSDATE) - c.PROCHAINE_DATE AS JOURS_DE_RETARD
              FROM CARTE_REVISION c
              JOIN QUESTION q  ON q.ID = c.QUESTION_ID
              JOIN CHOIX ch    ON ch.QUESTION_ID = q.ID AND ch.EST_CORRECT = 1
              JOIN QCM x       ON x.ID = q.QCM_ID
              JOIN DOCUMENT d  ON d.ID = x.DOCUMENT_ID
              JOIN MATIERE m   ON m.ID = d.MATIERE_ID
              LEFT JOIN CHUNK k ON k.ID = q.CHUNK_SOURCE_ID
             WHERE c.UTILISATEUR_ID = p_utilisateur_id
               AND c.PROCHAINE_DATE < TRUNC(SYSDATE) + 1     -- utilise idx_carte_echeance
             ORDER BY c.PROCHAINE_DATE, c.FACILITE;           -- les plus en retard et les plus difficiles d'abord
        RETURN v_curseur;
    END cartes_du_jour;

    -- -----------------------------------------------------------------
    PROCEDURE creer_cartes_depuis_erreurs (
        p_tentative_id  IN  TENTATIVE.ID%TYPE,
        p_nb_cartes     OUT PLS_INTEGER)
    IS
        -- Curseur explicite paramétré : questions du QCM de la tentative
        -- qui n'ont pas reçu de bonne réponse (fausses ou sans réponse)
        CURSOR c_erreurs (cp_tentative_id TENTATIVE.ID%TYPE) IS
            SELECT q.ID
              FROM TENTATIVE t
              JOIN QUESTION q ON q.QCM_ID = t.QCM_ID
             WHERE t.ID = cp_tentative_id
               AND NOT EXISTS (SELECT 1
                                 FROM REPONSE r
                                WHERE r.TENTATIVE_ID = t.ID
                                  AND r.QUESTION_ID  = q.ID
                                  AND r.EST_JUSTE    = 1);

        TYPE t_ids IS TABLE OF QUESTION.ID%TYPE;
        v_questions       t_ids;
        v_utilisateur_id  TENTATIVE.UTILISATEUR_ID%TYPE;
    BEGIN
        p_nb_cartes := 0;
        BEGIN
            SELECT UTILISATEUR_ID INTO v_utilisateur_id FROM TENTATIVE WHERE ID = p_tentative_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(c_err_tentative_inconnue,
                    'Tentative ' || p_tentative_id || ' inexistante');
        END;

        OPEN c_erreurs(p_tentative_id);
        LOOP
            -- BULK COLLECT ... LIMIT : lecture par paquets de 100 lignes,
            -- un seul aller-retour par paquet et une mémoire bornée même
            -- pour un QCM de grande taille
            FETCH c_erreurs BULK COLLECT INTO v_questions LIMIT 100;
            EXIT WHEN v_questions.COUNT = 0;

            -- MERGE : nouvelle carte si l'étudiant n'en a pas pour cette
            -- question, sinon remise à zéro de la série (la facilité est
            -- conservée, comme dans SM-2 après un échec)
            FORALL i IN 1 .. v_questions.COUNT
                MERGE INTO CARTE_REVISION c
                USING (SELECT v_utilisateur_id AS UTILISATEUR_ID,
                              v_questions(i)   AS QUESTION_ID
                         FROM DUAL) s
                   ON (c.UTILISATEUR_ID = s.UTILISATEUR_ID AND c.QUESTION_ID = s.QUESTION_ID)
                 WHEN MATCHED THEN UPDATE
                      SET c.REPETITIONS      = 0,
                          c.INTERVALLE_JOURS = 0,
                          c.PROCHAINE_DATE   = TRUNC(SYSDATE)
                 WHEN NOT MATCHED THEN
                      INSERT (UTILISATEUR_ID, QUESTION_ID)
                      VALUES (s.UTILISATEUR_ID, s.QUESTION_ID);

            p_nb_cartes := p_nb_cartes + SQL%ROWCOUNT;
        END LOOP;
        CLOSE c_erreurs;
    EXCEPTION
        WHEN OTHERS THEN
            -- ne jamais laisser un curseur ouvert en cas d'erreur
            IF c_erreurs%ISOPEN THEN
                CLOSE c_erreurs;
            END IF;
            RAISE;
    END creer_cartes_depuis_erreurs;

END pkg_revision;
/

-- ---------------------------------------------------------------------
-- f_taux_reussite : pourcentage de bonnes réponses d'un étudiant sur ses
-- tentatives terminées, pour une matière (ou toutes si p_matiere_id est
-- NULL). Renvoie NULL s'il n'a encore répondu à rien : « pas de donnée »
-- n'est pas « 0 % de réussite ».
-- Fonction autonome (hors package) pour pouvoir l'appeler directement
-- dans un SELECT, par exemple dans la vue v_progression_matiere.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION f_taux_reussite (
    p_utilisateur_id  IN UTILISATEUR.ID%TYPE,
    p_matiere_id      IN MATIERE.ID%TYPE DEFAULT NULL) RETURN NUMBER
IS
    v_taux NUMBER;
BEGIN
    SELECT ROUND(100 * SUM(r.EST_JUSTE) / NULLIF(COUNT(*), 0), 2)
      INTO v_taux
      FROM REPONSE r
      JOIN TENTATIVE t ON t.ID = r.TENTATIVE_ID
      JOIN QCM q       ON q.ID = t.QCM_ID
      JOIN DOCUMENT d  ON d.ID = q.DOCUMENT_ID
     WHERE t.UTILISATEUR_ID = p_utilisateur_id
       AND t.STATUT = 'TERMINEE'
       AND (p_matiere_id IS NULL OR d.MATIERE_ID = p_matiere_id);
    RETURN v_taux;
END f_taux_reussite;
/

-- ---------------------------------------------------------------------
-- Recompilation de pkg_qcm, qui attendait pkg_revision, puis de tout
-- objet resté invalide (par exemple des triggers invalidés par le DDL
-- de 02_donnees_test.sql relancé). Contrôle ensuite : aucun objet du
-- schéma ne doit rester invalide.
-- ---------------------------------------------------------------------
DECLARE
    v_nb PLS_INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM USER_OBJECTS WHERE OBJECT_NAME = 'PKG_QCM';
    IF v_nb > 0 THEN
        EXECUTE IMMEDIATE 'ALTER PACKAGE pkg_qcm COMPILE';
    END IF;
    DBMS_UTILITY.COMPILE_SCHEMA(schema => USER, compile_all => FALSE);
END;
/
SHOW ERRORS PACKAGE BODY pkg_revision
SHOW ERRORS PACKAGE BODY pkg_qcm
DECLARE
    v_liste VARCHAR2(4000);
BEGIN
    SELECT LISTAGG(OBJECT_NAME || ' (' || OBJECT_TYPE || ')', ', ') WITHIN GROUP (ORDER BY OBJECT_NAME)
      INTO v_liste
      FROM USER_OBJECTS
     WHERE STATUS <> 'VALID' AND OBJECT_TYPE <> 'MATERIALIZED VIEW';
    IF v_liste IS NOT NULL THEN
        RAISE_APPLICATION_ERROR(-20999, 'Objets invalides : ' || v_liste);
    END IF;
    DBMS_OUTPUT.PUT_LINE('pkg_revision, f_taux_reussite et pkg_qcm compilés, aucun objet invalide');
END;
/


-- =====================================================================
-- Tests de pkg_qcm et pkg_revision, sur les données de 02_donnees_test.sql
-- (Amine = utilisateur 2, Sarra = utilisateur 3). Tout est annulé par
-- le ROLLBACK final.
-- =====================================================================
PROMPT
PROMPT === Tests de pkg_qcm et pkg_revision
DECLARE
    v_qcm        QCM.ID%TYPE;
    v_q1         QUESTION.ID%TYPE;
    v_q2         QUESTION.ID%TYPE;
    v_q          QUESTION.ID%TYPE;
    v_tent       TENTATIVE.ID%TYPE;
    v_juste      REPONSE.EST_JUSTE%TYPE;
    v_score      TENTATIVE.SCORE%TYPE;
    v_nb         PLS_INTEGER;
    v_carte_id   CARTE_REVISION.ID%TYPE;
    v_carte      CARTE_REVISION%ROWTYPE;
    v_choix_ok   CHOIX.ID%TYPE;
    v_choix_ko   CHOIX.ID%TYPE;
    v_libelles   pkg_qcm.t_libelles;
    v_corrects   pkg_qcm.t_indicateurs;
    v_curseur    SYS_REFCURSOR;
    v_echecs     PLS_INTEGER := 0;

    -- une ligne de pkg_revision.cartes_du_jour
    TYPE t_carte_du_jour IS RECORD (
        CARTE_ID NUMBER, QUESTION_ID NUMBER, ENONCE VARCHAR2(1000), EXPLICATION CLOB,
        BONNE_REPONSE VARCHAR2(500), MATIERE VARCHAR2(100), COULEUR VARCHAR2(7),
        DOCUMENT VARCHAR2(255), NUM_PAGE NUMBER, FACILITE NUMBER, INTERVALLE_JOURS NUMBER,
        REPETITIONS NUMBER, PROCHAINE_DATE DATE, JOURS_DE_RETARD NUMBER);
    v_ligne t_carte_du_jour;

    PROCEDURE verifier (p_condition IN BOOLEAN, p_libelle IN VARCHAR2) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('OK     ' || p_libelle);
        ELSE
            DBMS_OUTPUT.PUT_LINE('ECHEC  ' || p_libelle);
            v_echecs := v_echecs + 1;
        END IF;
    END verifier;

    PROCEDURE lire_carte (p_id IN NUMBER, p_etape IN VARCHAR2 DEFAULT NULL) IS
    BEGIN
        SELECT * INTO v_carte FROM CARTE_REVISION WHERE ID = p_id;
        IF p_etape IS NOT NULL THEN
            DBMS_OUTPUT.PUT_LINE(RPAD('       ' || p_etape, 30)
                || 'EF = ' || TO_CHAR(v_carte.FACILITE, 'FM0D00', 'NLS_NUMERIC_CHARACTERS='',.''')
                || '   I = ' || LPAD(v_carte.INTERVALLE_JOURS, 2) || ' j'
                || '   n = ' || v_carte.REPETITIONS
                || '   prochaine = J+' || (v_carte.PROCHAINE_DATE - TRUNC(SYSDATE)));
        END IF;
    END lire_carte;
BEGIN
    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- pkg_qcm : création d''un QCM de 2 questions');
    pkg_qcm.creer_qcm(3, 'QCM test : transport', 2, 'facile', v_qcm);
    verifier(v_qcm IS NOT NULL, 'creer_qcm crée le QCM ' || v_qcm || ' sur le document Réseaux');

    v_libelles(1) := 'TCP'; v_corrects(1) := 1;
    v_libelles(2) := 'UDP'; v_corrects(2) := 1;
    BEGIN
        pkg_qcm.ajouter_question(v_qcm, 'Protocole fiable ?', NULL, NULL, v_libelles, v_corrects, v_q);
        verifier(FALSE, 'ajouter_question devait refuser 2 bonnes réponses');
    EXCEPTION
        WHEN pkg_qcm.e_bonne_reponse THEN
            verifier(TRUE, 'ajouter_question refuse 2 bonnes réponses (ORA-20022)');
    END;

    v_corrects(2) := 0;
    BEGIN
        pkg_qcm.ajouter_question(v_qcm, 'Protocole fiable ?', NULL, 3, v_libelles, v_corrects, v_q);
        verifier(FALSE, 'ajouter_question devait refuser un passage d''un autre document');
    EXCEPTION
        WHEN pkg_qcm.e_parametre_invalide THEN
            verifier(TRUE, 'ajouter_question refuse un passage source d''un autre document (ORA-20023)');
    END;

    v_libelles(1) := 'UDP';  v_corrects(1) := 0;
    v_libelles(2) := 'TCP';  v_corrects(2) := 1;
    v_libelles(3) := 'IP';   v_corrects(3) := 0;
    v_libelles(4) := 'ARP';  v_corrects(4) := 0;
    pkg_qcm.ajouter_question(v_qcm, 'Quel protocole garantit une livraison fiable et ordonnée ?',
        'TCP acquitte et retransmet les segments perdus.', 26, v_libelles, v_corrects, v_q1);
    v_libelles(1) := '53';   v_corrects(1) := 0;
    v_libelles(2) := '80';   v_corrects(2) := 0;
    v_libelles(3) := '443';  v_corrects(3) := 1;
    v_libelles(4) := '22';   v_corrects(4) := 0;
    pkg_qcm.ajouter_question(v_qcm, 'Quel port est utilisé par HTTPS ?',
        '443 pour HTTPS, 80 pour HTTP, 53 pour DNS, 22 pour SSH.', 28, v_libelles, v_corrects, v_q2);
    SELECT COUNT(*) INTO v_nb FROM CHOIX WHERE QUESTION_ID IN (v_q1, v_q2);
    verifier(v_nb = 8, 'ajouter_question insère 2 questions et leurs 8 choix (FORALL)');

    BEGIN
        pkg_qcm.ajouter_question(v_qcm, 'Question en trop', NULL, NULL, v_libelles, v_corrects, v_q);
        verifier(FALSE, 'ajouter_question devait refuser une 3e question');
    EXCEPTION
        WHEN pkg_qcm.e_qcm_complet THEN
            verifier(TRUE, 'ajouter_question refuse de dépasser NB_QUESTIONS (ORA-20024)');
    END;

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- pkg_qcm : tentative de Sarra');
    pkg_qcm.demarrer_tentative(v_qcm, 3, v_tent);
    SELECT ID INTO v_choix_ok FROM CHOIX WHERE QUESTION_ID = v_q1 AND EST_CORRECT = 1;
    SELECT MIN(ID) INTO v_choix_ko FROM CHOIX WHERE QUESTION_ID = v_q2 AND EST_CORRECT = 0;

    pkg_qcm.enregistrer_reponse(v_tent, v_q1, v_choix_ok, v_juste);
    verifier(v_juste = 1, 'enregistrer_reponse : bonne réponse, EST_JUSTE = 1');

    BEGIN
        pkg_qcm.enregistrer_reponse(v_tent, v_q2, v_choix_ok, v_juste);
        verifier(FALSE, 'enregistrer_reponse devait refuser un choix d''une autre question');
    EXCEPTION
        WHEN pkg_qcm.e_choix_hors_question THEN
            verifier(TRUE, 'enregistrer_reponse refuse un choix d''une autre question (ORA-20028)');
    END;
    BEGIN
        pkg_qcm.enregistrer_reponse(v_tent, 1, 2, v_juste);
        verifier(FALSE, 'enregistrer_reponse devait refuser une question d''un autre QCM');
    EXCEPTION
        WHEN pkg_qcm.e_question_hors_qcm THEN
            verifier(TRUE, 'enregistrer_reponse refuse une question d''un autre QCM (ORA-20027)');
    END;

    -- changement d'avis : bonne réponse puis mauvaise, une seule ligne gardée
    SELECT ID INTO v_q FROM CHOIX WHERE QUESTION_ID = v_q2 AND EST_CORRECT = 1;
    pkg_qcm.enregistrer_reponse(v_tent, v_q2, v_q, v_juste);
    pkg_qcm.enregistrer_reponse(v_tent, v_q2, v_choix_ko, v_juste);
    SELECT COUNT(*) INTO v_nb FROM REPONSE WHERE TENTATIVE_ID = v_tent AND QUESTION_ID = v_q2;
    verifier(v_nb = 1 AND v_juste = 0, 'enregistrer_reponse remplace la réponse précédente (une ligne, EST_JUSTE = 0)');

    pkg_qcm.terminer_tentative(v_tent, v_score, v_nb);
    verifier(v_score = 50, 'terminer_tentative : 1 bonne réponse sur 2, score = 50');
    verifier(v_nb = 1, 'terminer_tentative crée 1 carte pour la question ratée');
    SELECT ID INTO v_carte_id FROM CARTE_REVISION
     WHERE UTILISATEUR_ID = 3 AND QUESTION_ID = v_q2 AND PROCHAINE_DATE = TRUNC(SYSDATE);
    verifier(v_carte_id IS NOT NULL, 'la nouvelle carte ' || v_carte_id || ' est due aujourd''hui');

    BEGIN
        pkg_qcm.enregistrer_reponse(v_tent, v_q1, v_choix_ok, v_juste);
        verifier(FALSE, 'enregistrer_reponse devait refuser une tentative terminée');
    EXCEPTION
        WHEN pkg_qcm.e_tentative_fermee THEN
            verifier(TRUE, 'enregistrer_reponse refuse une tentative terminée (ORA-20026)');
    END;

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- pkg_qcm : fin de la tentative 3 d''Amine (QCM Java en cours)');
    pkg_qcm.terminer_tentative(3, v_score, v_nb);
    verifier(v_score = 20, '1 bonne réponse sur 5 (3 questions sans réponse) : score = 20');
    verifier(v_nb = 4, 'MERGE remet à zéro les 4 cartes existantes des questions 7 à 10');
    lire_carte(8);
    verifier(v_carte.REPETITIONS = 0 AND v_carte.PROCHAINE_DATE = TRUNC(SYSDATE) AND v_carte.FACILITE = 2.42,
             'carte 8 : série remise à zéro, due aujourd''hui, facilité 2,42 conservée');

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- pkg_revision : SM-2 sur la nouvelle carte de Sarra');
    lire_carte(v_carte_id, 'carte neuve');
    verifier(pkg_revision.simuler_intervalle(v_carte_id, 5) = 1,
             'simuler_intervalle(q = 5) annonce 1 jour');
    lire_carte(v_carte_id);
    verifier(v_carte.REPETITIONS = 0 AND v_carte.FACILITE = 2.5, 'simuler_intervalle ne modifie pas la carte');

    pkg_revision.maj_carte_sm2(v_carte_id, 5); lire_carte(v_carte_id, 'q = 5 (Facile)');
    verifier(v_carte.INTERVALLE_JOURS = 1 AND v_carte.REPETITIONS = 1 AND v_carte.FACILITE = 2.6,
             '1re réussite : I = 1, n = 1, EF = 2,5 + 0,1 = 2,6');
    pkg_revision.maj_carte_sm2(v_carte_id, 5); lire_carte(v_carte_id, 'q = 5 (Facile)');
    verifier(v_carte.INTERVALLE_JOURS = 6 AND v_carte.REPETITIONS = 2 AND v_carte.FACILITE = 2.7,
             '2e réussite : I = 6, n = 2, EF = 2,7');
    pkg_revision.maj_carte_sm2(v_carte_id, 4); lire_carte(v_carte_id, 'q = 4 (Bien)');
    verifier(v_carte.INTERVALLE_JOURS = 16 AND v_carte.REPETITIONS = 3 AND v_carte.FACILITE = 2.7,
             '3e réussite : I = ROUND(6 x 2,7) = 16, EF inchangée pour q = 4');
    verifier(v_carte.PROCHAINE_DATE = TRUNC(SYSDATE) + 16, 'prochaine date = aujourd''hui + 16 jours');
    pkg_revision.maj_carte_sm2(v_carte_id, 2); lire_carte(v_carte_id, 'q = 2 (échec)');
    verifier(v_carte.INTERVALLE_JOURS = 1 AND v_carte.REPETITIONS = 0 AND v_carte.FACILITE = 2.38,
             'échec : n = 0, I = 1, EF = 2,7 - 0,32 = 2,38');
    pkg_revision.maj_carte_sm2(v_carte_id, 0); lire_carte(v_carte_id, 'q = 0 (trou noir)');
    pkg_revision.maj_carte_sm2(v_carte_id, 0); lire_carte(v_carte_id, 'q = 0 (trou noir)');
    verifier(v_carte.FACILITE = 1.3, 'EF ne descend jamais sous 1,3 (2,38 - 0,8 = 1,58, puis plancher)');

    BEGIN
        pkg_revision.maj_carte_sm2(v_carte_id, 6);
        verifier(FALSE, 'maj_carte_sm2 devait refuser q = 6');
    EXCEPTION
        WHEN pkg_revision.e_qualite_invalide THEN
            verifier(TRUE, 'maj_carte_sm2 refuse une qualité hors de 0..5 (ORA-20030)');
    END;
    BEGIN
        pkg_revision.maj_carte_sm2(-1, 3);
        verifier(FALSE, 'maj_carte_sm2 devait refuser une carte inexistante');
    EXCEPTION
        WHEN pkg_revision.e_carte_inexistante THEN
            verifier(TRUE, 'maj_carte_sm2 refuse une carte inexistante (ORA-20031)');
    END;

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- pkg_revision : cartes du jour d''Amine (SYS_REFCURSOR)');
    v_curseur := pkg_revision.cartes_du_jour(2);
    v_nb := 0;
    LOOP
        FETCH v_curseur INTO v_ligne;
        EXIT WHEN v_curseur%NOTFOUND;
        v_nb := v_nb + 1;
        DBMS_OUTPUT.PUT_LINE('       carte ' || LPAD(v_ligne.CARTE_ID, 2)
            || '  retard ' || v_ligne.JOURS_DE_RETARD || ' j  '
            || RPAD(v_ligne.MATIERE, 20) || SUBSTR(v_ligne.ENONCE, 1, 55));
    END LOOP;
    CLOSE v_curseur;
    -- 5 cartes dues dans les données de test (2, 3, 5, 7, 8) + les cartes
    -- 9 et 10 remises à aujourd'hui par la fin de la tentative 3
    verifier(v_nb = 7, 'cartes_du_jour renvoie 7 cartes (5 dues + 2 remises à zéro)');

    -- -----------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('--- f_taux_reussite');
    verifier(f_taux_reussite(2, 1) = 60, 'Amine en Bases de données : 6 bonnes réponses sur 10 = 60 %');
    verifier(f_taux_reussite(2, 2) = 50, 'Amine en Java : 1 bonne réponse sur 2 répondues = 50 %');
    verifier(f_taux_reussite(3) = 50,    'Sarra, toutes matières : 50 %');
    verifier(f_taux_reussite(1) IS NULL, 'Admin sans réponse : NULL (pas de donnée, et non 0 %)');

    ROLLBACK;
    SELECT COUNT(*) INTO v_nb FROM CARTE_REVISION WHERE PROCHAINE_DATE <= TRUNC(SYSDATE);
    verifier(v_nb = 5, 'ROLLBACK final : données de test intactes (5 cartes dues)');

    IF v_echecs > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, v_echecs || ' test(s) en échec');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Tous les tests de pkg_qcm et pkg_revision sont passés.');
END;
/
