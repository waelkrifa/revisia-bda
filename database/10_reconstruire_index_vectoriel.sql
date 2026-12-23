-- =====================================================================
-- RevisIA - 10_reconstruire_index_vectoriel.sql
-- Reconstruit l'index vectoriel idx_chunk_vec APRÈS le chargement des
-- embeddings (import d'un document par le backend). Relançable.
--
-- Pourquoi : un index IVF (NEIGHBOR PARTITIONS) calcule ses centroïdes
-- au moment de sa création, à partir des vecteurs présents. Créé par
-- 01_tables.sql sur une table vide, il n'a pas de centroïdes utiles
-- (Oracle l'indique dans le journal d'alerte). Le recréer quand les
-- vecteurs sont là donne des partitions représentatives.
-- Le DROP + CREATE est la méthode la plus portable entre versions de
-- 23ai (DBMS_VECTOR.REBUILD_INDEX n'existe pas dans toutes).
--
-- Remarque : tant qu'il y a moins de pkg_recherche.c_seuil_approx
-- vecteurs (10 000), pkg_recherche fait une recherche exacte et
-- n'utilise pas cet index. Il sert dès que le volume augmente
-- (voir 08_performance.sql).
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
SET FEEDBACK OFF
SET LINESIZE 200

DROP INDEX IF EXISTS idx_chunk_vec;

CREATE VECTOR INDEX idx_chunk_vec ON CHUNK (EMBEDDING)
    ORGANIZATION NEIGHBOR PARTITIONS
    DISTANCE COSINE
    WITH TARGET ACCURACY 95;

-- statistiques à jour pour que l'optimiseur estime bien la table
BEGIN
    DBMS_STATS.GATHER_TABLE_STATS(ownname => USER, tabname => 'CHUNK', cascade => TRUE);
END;
/

DECLARE
    v_nb      PLS_INTEGER;
    v_statut  VARCHAR2(30);
BEGIN
    SELECT COUNT(*) INTO v_nb FROM CHUNK WHERE EMBEDDING IS NOT NULL;
    SELECT STATUS INTO v_statut FROM USER_INDEXES WHERE INDEX_NAME = 'IDX_CHUNK_VEC';
    DBMS_OUTPUT.PUT_LINE('idx_chunk_vec reconstruit : statut ' || v_statut
        || ', ' || v_nb || ' vecteur(s) indexé(s)');
    DBMS_OUTPUT.PUT_LINE('Mode de recherche utilisé par pkg_recherche : '
        || pkg_recherche.mode_recherche);
    IF v_statut <> 'VALID' THEN
        RAISE_APPLICATION_ERROR(-20099, 'Index vectoriel non valide');
    END IF;
END;
/
