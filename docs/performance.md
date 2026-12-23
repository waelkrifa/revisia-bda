# Mesures de performance

Script : [`database/08_performance.sql`](../database/08_performance.sql). Lancé en REVISIA, il génère le volume de test, mesure, puis supprime tout ce qu'il a créé.

## Conditions de mesure

- Oracle AI Database 26ai Free 23.26.4 dans Docker Desktop (Windows 11, 8 cœurs logiques). La version Free limite Oracle à 2 threads et 2 Go de RAM.
- Volume généré (identifiants à partir de 100001) :

  | Objet | Volume |
  | --- | --- |
  | Étudiants | 100 |
  | Matières | 200 |
  | Documents | 1 000 |
  | Passages vectorisés (384 dimensions) | 20 000 |
  | QCM | 2 000 |
  | Questions | 10 000 |
  | Tentatives terminées | 20 000 |
  | Cartes de révision | 10 000 |

- Vecteurs structurés comme de vrais embeddings : thème de la matière, plus particularité du document, plus bruit. Les passages d'un même cours se ressemblent donc. Un premier essai avec des vecteurs purement aléatoires donnait un rappel de 32 % : sans regroupement, un index IVF n'a pas de sens.
- Chaque requête est exécutée une fois à blanc (cache chaud), puis 20 fois (recherche vectorielle) ou 50 fois (vue). Le tableau donne le temps moyen. Le plan de chaque requête est affiché par `EXPLAIN PLAN` et `DBMS_XPLAN`, et une exécution isolée est chronométrée par `SET TIMING ON`.

## Résultats

| Cas | Temps moyen | Plan d'exécution | Analyse |
| --- | ---: | --- | --- |
| Création de `idx_chunk_vec` (IVF, 20 000 vecteurs) | 44 s | `CREATE VECTOR INDEX … NEIGHBOR PARTITIONS` | La construction calcule les centroïdes (k-means) : à faire une fois, la nuit ou après un gros import (script 10), jamais à chaque requête. |
| A1. Recherche exacte, 20 000 passages (`FETCH EXACT`) | 15,3 ms | `TABLE ACCESS FULL CHUNK` + `SORT ORDER BY STOPKEY` | Distance calculée avec les 20 000 vecteurs puis tri : le coût croît avec le nombre de passages. |
| A2. Recherche approchée avec `idx_chunk_vec` (`FETCH APPROX`) | 2,6 ms | Lecture des `IVF_FLAT_CENTROIDS`, puis des seules partitions proches | 6 fois plus rapide que A1 avec un rappel@10 de 100 % : l'index ne lit que les partitions dont le centroïde est proche de la question. |
| A3. Recherche exacte limitée à un document (20 passages) | 0,2 ms | `INDEX RANGE SCAN UQ_CHUNK_ORDRE` + tri de 20 lignes | C'est le cas réel de RevisIA : on explique toujours un document précis, et l'index sur `(DOCUMENT_ID, ORDRE)` réduit la recherche à 20 vecteurs. |
| A4. Recherche approchée sans `idx_chunk_vec` | 13,8 ms | `TABLE ACCESS FULL CHUNK` | Sans index, `APPROX` retombe sur un parcours complet : même coût que A1. |
| Rappel@10 de la recherche approchée (20 requêtes) | 100 % | — | Sur des vecteurs regroupés par cours, l'index retrouve les 10 vrais plus proches voisins. |
| B1. `v_progression_matiere`, un étudiant, avec index FK | 1,99 ms | `VIEW PUSHED PREDICATE` + `INDEX RANGE SCAN IDX_DOCUMENT_MATIERE` | L'optimiseur pousse le filtre sur l'étudiant dans les agrégats et utilise bien les index des clés étrangères. |
| B1. `v_progression_matiere`, un étudiant, sans index FK | 2,18 ms | `HASH JOIN` + `TABLE ACCESS FULL` | Gain faible (environ 10 %) : à ce volume, les tables tiennent en mémoire et un parcours complet ne coûte presque rien. |
| B2. `v_progression_matiere`, toute la vue, avec index FK | 7,67 ms | `HASH GROUP BY` + `HASH JOIN` | Sans filtre, il faut tout agréger : les index n'apportent rien. |
| B2. `v_progression_matiere`, toute la vue, sans index FK | 6,24 ms | `HASH GROUP BY` + `TABLE ACCESS FULL` | Légèrement plus rapide : des parcours complets en lecture multibloc battent les accès par index quand on lit tout. |
| B3. Suppression en cascade d'une matière, avec index FK | 18,5 ms | `ON DELETE CASCADE` par index | Pour chaque ligne parente supprimée, Oracle trouve les lignes filles par l'index. |
| B3. Suppression en cascade d'une matière, sans index FK | 74,7 ms | Un parcours complet de chaque table fille, par ligne parente | 4 fois plus lent. Sans index sur la clé étrangère, Oracle verrouille aussi toute la table fille pendant la suppression. C'est la vraie raison d'être de ces index. |

## Constats et décisions

1. **`FETCH FIRST` n'est pas une recherche exacte sous Oracle 23.26.** Le premier passage du script a montré, dans `EXPLAIN PLAN`, qu'un `FETCH FIRST` sans mot-clé utilise l'index IVF dès qu'il existe : la recherche est donc approchée. Seul `FETCH EXACT FIRST` force le parcours complet. `pkg_recherche` a été corrigé en conséquence (commit `fix(db): recherche exacte garantie par FETCH EXACT`).
2. **Seuil EXACTE / APPROCHÉE de `pkg_recherche` (10 000 vecteurs).** Les mesures confirment ce choix :
   - en dessous, la recherche exacte reste à quelques millisecondes et donne toujours les vrais voisins ;
   - avec un filtre sur le document, elle descend à 0,2 ms ;
   - au-delà, l'index IVF divise le temps par 6, à condition d'être reconstruit après les gros imports (script 10).
3. **Index sur les clés étrangères.** Ils ne servent presque pas aux lectures de la vue à ce volume. Ils sont gardés pour les suppressions en cascade (4 fois plus rapides) et pour éviter le verrouillage de la table fille. Leur effet sur les lectures grandirait avec le volume.
