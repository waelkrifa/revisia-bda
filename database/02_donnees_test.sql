-- =====================================================================
-- RevisIA - 02_donnees_test.sql
-- Jeu de données de test : 3 utilisateurs, 4 matières, 3 documents
-- indexés (10 passages chacun, embeddings NULL), 2 fiches, 2 QCM de
-- 5 questions à 4 choix, 3 tentatives et 12 réponses, 10 cartes SM-2.
-- À exécuter en REVISIA sur FREEPDB1, après 01_tables.sql. Relançable.
--
-- Comptes de test (mot de passe identique pour les trois : Revisia2026)
--   admin@revisia.tn   ADMIN
--   amine@revisia.tn   ETUDIANT  (Bases de données, Programmation Java)
--   sarra@revisia.tn   ETUDIANT  (Réseaux, Systèmes d'exploitation)
-- MOT_DE_PASSE_HASH contient une empreinte bcrypt (coût 12), jamais le
-- mot de passe en clair : c'est ce que le backend vérifiera à la connexion.
--
-- Choix : ID fixes et lisibles (CHOIX n de la question q = 4*(q-1)+n),
-- pour que les réponses et les cartes se lisent sans requête. Les
-- compteurs IDENTITY sont recalés à la fin du script. Les dates sont
-- relatives à SYSDATE : les cartes « dues aujourd'hui » le restent quel
-- que soit le jour où le script est lancé.
-- =====================================================================

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET DEFINE OFF
SET FEEDBACK OFF
SET SERVEROUTPUT ON

-- ---------------------------------------------------------------------
-- 0. Nettoyage : supprimer les utilisateurs suffit, les ON DELETE
--    CASCADE de 01_tables.sql emportent matières, documents, passages,
--    fiches, QCM, questions, choix, tentatives, réponses et cartes.
-- ---------------------------------------------------------------------
DELETE FROM UTILISATEUR;
DELETE FROM JOURNAL_AUDIT;

-- ---------------------------------------------------------------------
-- 1. UTILISATEUR
-- ---------------------------------------------------------------------
INSERT INTO UTILISATEUR (ID, NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE, DATE_CREATION) VALUES
    (1, 'Admin RevisIA', 'admin@revisia.tn', '$2b$12$z3xoOD9LhryI4QIJmbOLHelkf0ppWaZDD0TSxsRV62vDYx/tQSHhy', 'ADMIN',    SYSTIMESTAMP - INTERVAL '60' DAY);
INSERT INTO UTILISATEUR (ID, NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE, DATE_CREATION) VALUES
    (2, 'Amine Ben Salah', 'amine@revisia.tn', '$2b$12$z3xoOD9LhryI4QIJmbOLHelkf0ppWaZDD0TSxsRV62vDYx/tQSHhy', 'ETUDIANT', SYSTIMESTAMP - INTERVAL '30' DAY);
INSERT INTO UTILISATEUR (ID, NOM, EMAIL, MOT_DE_PASSE_HASH, ROLE, DATE_CREATION) VALUES
    (3, 'Sarra Trabelsi', 'sarra@revisia.tn', '$2b$12$z3xoOD9LhryI4QIJmbOLHelkf0ppWaZDD0TSxsRV62vDYx/tQSHhy', 'ETUDIANT', SYSTIMESTAMP - INTERVAL '25' DAY);

-- ---------------------------------------------------------------------
-- 2. MATIERE (la matière 4 n'a pas encore de document : cas « vide »)
-- ---------------------------------------------------------------------
INSERT INTO MATIERE (ID, UTILISATEUR_ID, NOM, COULEUR) VALUES (1, 2, 'Bases de données',         '#4F46E5');
INSERT INTO MATIERE (ID, UTILISATEUR_ID, NOM, COULEUR) VALUES (2, 2, 'Programmation Java',       '#0EA5E9');
INSERT INTO MATIERE (ID, UTILISATEUR_ID, NOM, COULEUR) VALUES (3, 3, 'Réseaux',                  '#15803D');
INSERT INTO MATIERE (ID, UTILISATEUR_ID, NOM, COULEUR) VALUES (4, 3, 'Systèmes d''exploitation', '#C2410C');

-- ---------------------------------------------------------------------
-- 3. DOCUMENT (tous INDEXE : prérequis du futur trigger trg_doc_statut
--    pour générer fiches et QCM)
-- ---------------------------------------------------------------------
INSERT INTO DOCUMENT (ID, MATIERE_ID, TITRE, TYPE_SOURCE, NB_PAGES, STATUT, DATE_IMPORT) VALUES
    (1, 1, 'SQL avancé : jointures, agrégats et sous-requêtes', 'PDF', 12, 'INDEXE', SYSTIMESTAMP - INTERVAL '20' DAY);
INSERT INTO DOCUMENT (ID, MATIERE_ID, TITRE, TYPE_SOURCE, NB_PAGES, STATUT, DATE_IMPORT) VALUES
    (2, 2, 'Java : programmation orientée objet et collections', 'PDF', 15, 'INDEXE', SYSTIMESTAMP - INTERVAL '15' DAY);
INSERT INTO DOCUMENT (ID, MATIERE_ID, TITRE, TYPE_SOURCE, NB_PAGES, STATUT, DATE_IMPORT) VALUES
    (3, 3, 'Le modèle TCP/IP et l''adressage IPv4', 'PDF', 10, 'INDEXE', SYSTIMESTAMP - INTERVAL '10' DAY);

-- ---------------------------------------------------------------------
-- 4. CHUNK : 10 passages par document, EMBEDDING NULL (calculé en
--    phase 4 par le backend). Les textes utilisent q'[...]' pour ne
--    pas avoir à doubler les apostrophes.
-- ---------------------------------------------------------------------
-- Document 1 : SQL avancé
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (1, 1, 1, 1,
    q'[Le langage SQL est déclaratif : on décrit le résultat attendu et non la manière de l'obtenir. C'est l'optimiseur du SGBD qui choisit le plan d'exécution, par exemple l'ordre des jointures ou l'utilisation d'un index. Une requête SELECT se lit dans l'ordre logique FROM, WHERE, GROUP BY, HAVING, SELECT puis ORDER BY.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (2, 1, 2, 2,
    q'[La jointure interne (INNER JOIN) ne conserve que les couples de lignes qui vérifient la condition de jointure. Une ligne d'EMPLOYE sans département correspondant disparaît du résultat. Écrire la condition dans la clause ON plutôt que dans WHERE rend la requête plus lisible et sépare la jointure du filtrage.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (3, 1, 3, 3,
    q'[La jointure externe gauche (LEFT OUTER JOIN) renvoie toutes les lignes de la table de gauche, même celles qui n'ont aucune correspondance à droite : les colonnes de droite valent alors NULL. Elle sert par exemple à lister tous les clients, y compris ceux qui n'ont passé aucune commande. RIGHT JOIN et FULL JOIN suivent le même principe.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (4, 1, 4, 4,
    q'[Le produit cartésien (CROSS JOIN) associe chaque ligne de la première table à chaque ligne de la seconde : 100 lignes croisées avec 50 lignes donnent 5 000 lignes. Il apparaît souvent par erreur quand on oublie la condition de jointure. La jointure naturelle (NATURAL JOIN) joint automatiquement sur les colonnes de même nom, ce qui est fragile si le schéma évolue.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (5, 1, 5, 5,
    q'[Les fonctions d'agrégat COUNT, SUM, AVG, MIN et MAX calculent une valeur unique à partir d'un ensemble de lignes. COUNT(*) compte toutes les lignes, alors que COUNT(colonne) ignore les valeurs NULL. AVG ignore aussi les NULL : la moyenne de 10, NULL et 20 vaut 15 et non 10.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (6, 1, 6, 6,
    q'[GROUP BY regroupe les lignes qui ont la même valeur sur les colonnes indiquées, et chaque groupe produit une ligne de résultat. La clause WHERE filtre les lignes avant le regroupement, tandis que HAVING filtre les groupes après le calcul des agrégats. Exemple : HAVING COUNT(*) > 5 ne garde que les départements de plus de cinq employés.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (7, 1, 7, 7,
    q'[Toute colonne du SELECT qui n'est pas dans une fonction d'agrégat doit figurer dans le GROUP BY, sinon Oracle lève l'erreur ORA-00979. Sur un ensemble vide ou ne contenant que des NULL, COUNT(colonne) renvoie 0 alors que SUM, AVG, MIN et MAX renvoient NULL.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (8, 1, 8, 8,
    q'[Une sous-requête est une requête imbriquée dans une autre. Elle est corrélée lorsqu'elle fait référence à une colonne de la requête externe et elle est alors réévaluée pour chaque ligne. EXISTS est vrai dès que la sous-requête renvoie au moins une ligne : le SGBD peut s'arrêter à la première trouvée, ce qui le rend souvent efficace.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (9, 1, 9, 9,
    q'[Attention au piège de NOT IN : si la sous-requête renvoie au moins une valeur NULL, la condition x NOT IN (...) n'est jamais vraie et la requête ne renvoie aucune ligne. En effet, x <> NULL vaut UNKNOWN en logique à trois valeurs. NOT EXISTS n'a pas ce problème et doit lui être préféré.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (10, 1, 11, 10,
    q'[Les opérateurs ensemblistes UNION, UNION ALL, INTERSECT et MINUS combinent les résultats de deux requêtes ayant le même nombre de colonnes de types compatibles. UNION élimine les doublons, ce qui impose un tri ou un hachage, alors que UNION ALL les conserve et coûte moins cher. Seul le dernier SELECT peut porter un ORDER BY.]');

-- Document 2 : Java
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (11, 2, 1, 1,
    q'[Une classe Java décrit l'état (les attributs) et le comportement (les méthodes) d'un ensemble d'objets. L'encapsulation consiste à déclarer les attributs private et à n'y accéder que par des méthodes publiques, ce qui permet de contrôler les modifications et de changer l'implémentation sans casser le code appelant.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (12, 2, 2, 2,
    q'[L'héritage se déclare avec le mot-clé extends : class Etudiant extends Personne. La sous-classe hérite des membres non privés et peut appeler le constructeur parent avec super(...), qui doit être la première instruction du constructeur. Java n'autorise qu'une seule classe parente : il n'y a pas d'héritage multiple de classes.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (13, 2, 4, 3,
    q'[Le polymorphisme permet de manipuler des objets de classes différentes à travers un type commun. Une méthode redéfinie avec @Override est choisie à l'exécution selon le type réel de l'objet et non selon le type déclaré de la variable : c'est la liaison dynamique. La surcharge, elle, est résolue à la compilation d'après les types des paramètres.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (14, 2, 5, 4,
    q'[Une interface définit un contrat que les classes s'engagent à respecter avec implements. Une classe peut implémenter plusieurs interfaces. Depuis Java 8, une interface peut contenir des méthodes default avec un corps et des méthodes static. Elle ne peut pas avoir d'attributs d'instance : ses champs sont implicitement public static final.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (15, 2, 6, 5,
    q'[Une classe abstraite, déclarée abstract, ne peut pas être instanciée. Contrairement à une interface, elle peut avoir des attributs, des constructeurs et des méthodes concrètes, à côté de méthodes abstraites que les sous-classes doivent implémenter. On la choisit quand plusieurs classes partagent un état et du code communs.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (16, 2, 8, 6,
    q'[Le framework Collections propose trois familles principales. List (ArrayList, LinkedList) garde l'ordre d'insertion et accepte les doublons. Set (HashSet, TreeSet) n'accepte pas de doublons. Map (HashMap, TreeMap) associe des clés uniques à des valeurs. ArrayList offre un accès par indice en temps constant, LinkedList des insertions rapides en tête.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (17, 2, 9, 7,
    q'[HashSet et HashMap s'appuient sur hashCode() pour choisir le compartiment d'un objet, puis sur equals() pour comparer les objets du même compartiment. Si l'on redéfinit equals() sans redéfinir hashCode(), deux objets égaux peuvent tomber dans des compartiments différents et la collection contiendra des doublons. Le contrat impose : a.equals(b) implique a.hashCode() == b.hashCode().]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (18, 2, 10, 8,
    q'[Les génériques permettent d'écrire List<String> au lieu de List : le compilateur vérifie le type des éléments et les conversions explicites deviennent inutiles. À l'exécution, l'information de type est effacée (type erasure), si bien qu'on ne peut pas écrire new T() ni tester instanceof List<String>.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (19, 2, 12, 9,
    q'[Java distingue les exceptions vérifiées (checked), comme IOException ou SQLException, que le compilateur oblige à traiter avec try/catch ou à déclarer avec throws, et les exceptions non vérifiées, qui héritent de RuntimeException : NullPointerException, ArithmeticException ou IllegalArgumentException. Ces dernières signalent en général une erreur de programmation.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (20, 2, 14, 10,
    q'[L'instruction try-with-resources ferme automatiquement les ressources déclarées entre parenthèses, à condition qu'elles implémentent AutoCloseable : try (Connection c = ds.getConnection()) { ... }. La fermeture a lieu même si une exception est levée, ce qui remplace avantageusement un bloc finally écrit à la main.]');

-- Document 3 : Réseaux
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (21, 3, 1, 1,
    q'[Le modèle TCP/IP organise les communications en quatre couches : accès réseau, Internet, transport et application. Chaque couche ajoute son en-tête aux données reçues de la couche supérieure, c'est l'encapsulation. Le modèle OSI, plus théorique, en compte sept.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (22, 3, 2, 2,
    q'[La couche Internet est assurée par le protocole IP, qui achemine les paquets de proche en proche à travers les routeurs sans garantir ni leur arrivée ni leur ordre : c'est un service « au mieux » (best effort). Chaque routeur consulte sa table de routage pour choisir l'interface de sortie.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (23, 3, 3, 3,
    q'[Une adresse IPv4 est un nombre de 32 bits noté en quatre octets décimaux, par exemple 192.168.1.10. Le masque, noté /24 ou 255.255.255.0, sépare la partie réseau de la partie hôte. Dans un réseau /24, il y a 256 adresses dont 254 attribuables : la première désigne le réseau et la dernière sert à la diffusion (broadcast).]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (24, 3, 4, 4,
    q'[Le découpage en sous-réseaux consiste à emprunter des bits de la partie hôte. Un réseau 192.168.1.0/24 découpé en /26 donne quatre sous-réseaux de 64 adresses, soit 62 hôtes chacun : 192.168.1.0, .64, .128 et .192. Le nombre d'hôtes d'un sous-réseau vaut 2 puissance (32 - préfixe), moins 2.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (25, 3, 5, 5,
    q'[Les plages privées 10.0.0.0/8, 172.16.0.0/12 et 192.168.0.0/16 ne sont pas routées sur Internet. Le NAT, configuré sur le routeur de sortie, remplace l'adresse privée source par l'adresse publique du routeur, ce qui permet à tout un réseau local de partager une seule adresse publique.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (26, 3, 6, 6,
    q'[TCP est un protocole de transport orienté connexion. La connexion s'ouvre par une poignée de main en trois temps : SYN, SYN-ACK puis ACK. TCP numérote les octets, acquitte ce qu'il reçoit et retransmet les segments perdus, ce qui garantit une livraison fiable et ordonnée. Le contrôle de flux par fenêtre glissante évite de saturer le récepteur.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (27, 3, 7, 7,
    q'[UDP est un protocole de transport sans connexion : il envoie des datagrammes sans acquittement ni retransmission. Son en-tête ne fait que 8 octets contre 20 au minimum pour TCP. On l'utilise quand la rapidité compte plus que la fiabilité : DNS, streaming, voix sur IP ou jeux en ligne.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (28, 3, 8, 8,
    q'[Un port, codé sur 16 bits, identifie l'application destinataire sur une machine. Les ports bien connus sont inférieurs à 1024 : 22 pour SSH, 53 pour DNS, 80 pour HTTP et 443 pour HTTPS. Le couple adresse IP et port forme une socket, et une connexion TCP est identifiée par les deux sockets de ses extrémités.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (29, 3, 9, 9,
    q'[Le DNS traduit un nom de domaine en adresse IP. Le résolveur interroge d'abord un serveur racine, puis le serveur du domaine de premier niveau (.tn, .com), puis le serveur faisant autorité pour le domaine. Les réponses sont mises en cache pendant une durée fixée par le TTL de l'enregistrement.]');
INSERT INTO CHUNK (ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU) VALUES (30, 3, 10, 10,
    q'[Le protocole ARP permet à une machine de trouver l'adresse MAC correspondant à une adresse IP de son réseau local. Elle diffuse une requête « qui a 192.168.1.1 ? » et le propriétaire répond avec son adresse MAC, que l'émetteur garde dans son cache ARP. ARP ne franchit pas les routeurs.]');

-- ---------------------------------------------------------------------
-- 5. FICHE : contenu Markdown construit avec CHR(10). SQL*Plus traite
--    une ligne de script qui commence par # comme une commande et une
--    ligne vide comme une fin d'instruction : le Markdown n'est donc pas
--    écrit sur plusieurs lignes brutes.
-- ---------------------------------------------------------------------
INSERT INTO FICHE (ID, DOCUMENT_ID, TITRE, CONTENU, DATE_GENERATION) VALUES (1, 1, 'Fiche : jointures et agrégats en SQL',
    '## Définitions' || CHR(10) ||
    '- **Jointure interne** : ne garde que les lignes qui ont une correspondance dans les deux tables [p. 2]' || CHR(10) ||
    '- **Jointure externe gauche** : garde toutes les lignes de gauche, les colonnes de droite valent NULL sans correspondance [p. 3]' || CHR(10) ||
    '- **Sous-requête corrélée** : sous-requête qui utilise une colonne de la requête externe, réévaluée pour chaque ligne [p. 8]' || CHR(10) || CHR(10) ||
    '## Points clés' || CHR(10) ||
    '- WHERE filtre les lignes avant GROUP BY, HAVING filtre les groupes après [p. 6]' || CHR(10) ||
    '- COUNT(colonne) et AVG ignorent les NULL, COUNT(*) non [p. 5]' || CHR(10) ||
    '- NOT IN ne renvoie rien si la sous-requête contient un NULL : préférer NOT EXISTS [p. 9]' || CHR(10) ||
    '- UNION ALL est moins coûteux que UNION car il ne supprime pas les doublons [p. 11]' || CHR(10) || CHR(10) ||
    '## Exemple' || CHR(10) ||
    '```sql' || CHR(10) ||
    'SELECT d.NOM, COUNT(e.ID) AS NB' || CHR(10) ||
    'FROM DEPARTEMENT d LEFT JOIN EMPLOYE e ON e.DEPT_ID = d.ID' || CHR(10) ||
    'GROUP BY d.NOM HAVING COUNT(e.ID) > 5' || CHR(10) ||
    '```' || CHR(10) ||
    'Liste les départements de plus de cinq employés, y compris ceux sans employé avant le filtre HAVING [p. 3] [p. 6]',
    SYSTIMESTAMP - INTERVAL '19' DAY);

INSERT INTO FICHE (ID, DOCUMENT_ID, TITRE, CONTENU, DATE_GENERATION) VALUES (2, 3, 'Fiche : TCP/IP et adressage IPv4',
    '## Définitions' || CHR(10) ||
    '- **Encapsulation** : chaque couche ajoute son en-tête aux données de la couche supérieure [p. 1]' || CHR(10) ||
    '- **Masque de sous-réseau** : sépare la partie réseau de la partie hôte d''une adresse IPv4 [p. 3]' || CHR(10) ||
    '- **Socket** : couple adresse IP et port qui identifie une extrémité de communication [p. 8]' || CHR(10) || CHR(10) ||
    '## Points clés' || CHR(10) ||
    '- Un /24 contient 254 adresses d''hôtes, un /26 en contient 62 [p. 3] [p. 4]' || CHR(10) ||
    '- TCP est fiable et orienté connexion (SYN, SYN-ACK, ACK), UDP est rapide et sans connexion [p. 6] [p. 7]' || CHR(10) ||
    '- Le NAT permet à un réseau privé de partager une adresse publique [p. 5]' || CHR(10) ||
    '- ARP trouve l''adresse MAC d''une IP locale et ne franchit pas les routeurs [p. 10]' || CHR(10) || CHR(10) ||
    '## Exemple' || CHR(10) ||
    '192.168.1.0/24 découpé en /26 : 192.168.1.0, .64, .128 et .192, chacun avec 62 hôtes [p. 4]',
    SYSTIMESTAMP - INTERVAL '9' DAY);

-- ---------------------------------------------------------------------
-- 6. QCM, QUESTION et CHOIX
--    Exactement un choix correct par question (règle vérifiée plus tard
--    par pkg_qcm.ajouter_question). La position de la bonne réponse
--    varie pour ne pas biaiser les tests.
-- ---------------------------------------------------------------------
INSERT INTO QCM (ID, DOCUMENT_ID, TITRE, NB_QUESTIONS, DIFFICULTE) VALUES (1, 1, 'QCM : jointures et agrégats', 5, 'MOYEN');
INSERT INTO QCM (ID, DOCUMENT_ID, TITRE, NB_QUESTIONS, DIFFICULTE) VALUES (2, 2, 'QCM : POO et collections Java', 5, 'FACILE');

-- QCM 1 (SQL) : questions 1 à 5, choix 1 à 20
INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (1, 1,
    q'[Quelle jointure renvoie toutes les lignes de la table de gauche, même sans correspondance dans la table de droite ?]',
    q'[La jointure externe gauche conserve toutes les lignes de gauche et met NULL dans les colonnes de droite quand il n'y a pas de correspondance.]', 3);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (1, 1, 'INNER JOIN', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (2, 1, 'LEFT OUTER JOIN', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (3, 1, 'CROSS JOIN', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (4, 1, 'NATURAL JOIN', 0);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (2, 1,
    q'[Quelle clause filtre les groupes après un GROUP BY ?]',
    q'[WHERE agit sur les lignes avant le regroupement. HAVING agit sur les groupes, après le calcul des agrégats.]', 6);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (5, 2, 'WHERE', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (6, 2, 'ORDER BY', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (7, 2, 'HAVING', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (8, 2, 'DISTINCT', 0);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (3, 1,
    q'[Que renvoie COUNT(colonne) si toutes les valeurs de la colonne sont NULL ?]',
    q'[COUNT(colonne) ignore les NULL : il ne compte rien et renvoie 0. SUM, AVG, MIN et MAX renverraient NULL.]', 7);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (9,  3, '0', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (10, 3, 'NULL', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (11, 3, 'Le nombre total de lignes', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (12, 3, 'Une erreur ORA-00979', 0);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (4, 1,
    q'[Quel opérateur est vrai dès que la sous-requête renvoie au moins une ligne ?]',
    q'[EXISTS teste seulement la présence d'au moins une ligne. Le SGBD peut s'arrêter à la première ligne trouvée.]', 8);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (13, 4, '= ANY', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (14, 4, 'ALL', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (15, 4, 'IS NOT NULL', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (16, 4, 'EXISTS', 1);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (5, 1,
    q'[Pourquoi une condition x NOT IN (sous-requête) peut-elle ne renvoyer aucune ligne ?]',
    q'[Si la sous-requête contient un NULL, x <> NULL vaut UNKNOWN : la condition n'est jamais vraie. NOT EXISTS évite ce piège.]', 9);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (17, 5, 'Parce que NOT IN est limité à 1 000 valeurs', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (18, 5, 'Parce que la sous-requête doit être corrélée', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (19, 5, 'Parce que la sous-requête renvoie au moins une valeur NULL', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (20, 5, 'Parce que NOT IN ne fonctionne pas sur les chaînes', 0);

-- QCM 2 (Java) : questions 6 à 10, choix 21 à 40
INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (6, 2,
    q'[Quel mot-clé permet à une classe d'hériter d'une autre classe ?]',
    q'[extends déclare la classe parente. implements sert aux interfaces, et super appelle le constructeur ou une méthode du parent.]', 12);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (21, 6, 'implements', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (22, 6, 'extends', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (23, 6, 'inherits', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (24, 6, 'super', 0);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (7, 2,
    q'[Quelle collection n'accepte pas de doublons ?]',
    q'[Les implémentations de Set, comme HashSet, refusent les doublons. Les List les acceptent.]', 16);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (25, 7, 'ArrayList', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (26, 7, 'LinkedList', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (27, 7, 'HashSet', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (28, 7, 'ArrayDeque', 0);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (8, 2,
    q'[Quelle méthode faut-il redéfinir en même temps que equals() pour qu'un objet fonctionne correctement comme clé de HashMap ?]',
    q'[HashMap choisit le compartiment avec hashCode() puis compare avec equals(). Deux objets égaux doivent avoir le même hashCode().]', 17);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (29, 8, 'toString()', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (30, 8, 'hashCode()', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (31, 8, 'compareTo()', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (32, 8, 'clone()', 0);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (9, 2,
    q'[Laquelle de ces exceptions est une exception vérifiée (checked) ?]',
    q'[IOException doit être traitée ou déclarée avec throws. Les trois autres héritent de RuntimeException et ne sont pas vérifiées.]', 19);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (33, 9, 'NullPointerException', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (34, 9, 'ArithmeticException', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (35, 9, 'IllegalArgumentException', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (36, 9, 'IOException', 1);

INSERT INTO QUESTION (ID, QCM_ID, ENONCE, EXPLICATION, CHUNK_SOURCE_ID) VALUES (10, 2,
    q'[Depuis Java 8, que peut contenir une interface ?]',
    q'[Une interface peut avoir des méthodes default avec un corps et des méthodes static, mais ni constructeur ni attribut d'instance.]', 14);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (37, 10, 'Des méthodes default avec un corps', 1);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (38, 10, 'Des constructeurs', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (39, 10, 'Des attributs d''instance modifiables', 0);
INSERT INTO CHOIX (ID, QUESTION_ID, LIBELLE, EST_CORRECT) VALUES (40, 10, 'Plusieurs classes parentes', 0);

-- ---------------------------------------------------------------------
-- 7. TENTATIVE et REPONSE (étudiant Amine, ID 2)
--    EST_JUSTE et SCORE sont écrits à la main, de façon cohérente avec
--    CHOIX.EST_CORRECT : à la première installation, les triggers qui les
--    calculent (06_triggers.sql) n'existent pas encore. Si le script est
--    relancé après 06, les triggers recalculent les mêmes valeurs.
-- ---------------------------------------------------------------------
-- Tentative 1 : QCM SQL, 2 bonnes réponses sur 5, score 40
INSERT INTO TENTATIVE (ID, QCM_ID, UTILISATEUR_ID, DATE_DEBUT, SCORE, STATUT) VALUES
    (1, 1, 2, SYSTIMESTAMP - INTERVAL '12' DAY, 40, 'TERMINEE');
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (1, 1, 1, 2,  1);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (2, 1, 2, 5,  0);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (3, 1, 3, 10, 0);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (4, 1, 4, 16, 1);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (5, 1, 5, 17, 0);

-- Tentative 2 : même QCM repassé après révision, 4 sur 5, score 80
INSERT INTO TENTATIVE (ID, QCM_ID, UTILISATEUR_ID, DATE_DEBUT, SCORE, STATUT) VALUES
    (2, 1, 2, SYSTIMESTAMP - INTERVAL '5' DAY, 80, 'TERMINEE');
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (6,  2, 1, 2,  1);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (7,  2, 2, 7,  1);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (8,  2, 3, 9,  1);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (9,  2, 4, 16, 1);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (10, 2, 5, 18, 0);

-- Tentative 3 : QCM Java en cours, 2 réponses sur 5 dont 1 juste.
-- Score provisoire 20 (1 sur 5), comme le maintient trg_tentative_score.
INSERT INTO TENTATIVE (ID, QCM_ID, UTILISATEUR_ID, DATE_DEBUT, SCORE, STATUT) VALUES
    (3, 2, 2, SYSTIMESTAMP - INTERVAL '2' HOUR, 20, 'EN_COURS');
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (11, 3, 6, 22, 1);
INSERT INTO REPONSE (ID, TENTATIVE_ID, QUESTION_ID, CHOIX_ID, EST_JUSTE) VALUES (12, 3, 7, 25, 0);

-- ---------------------------------------------------------------------
-- 8. CARTE_REVISION (Amine) : états SM-2 plausibles.
--    REPETITIONS 0 = carte nouvelle ou ratée, intervalles 1 puis 6 puis
--    intervalle × facilité. 5 cartes sont dues (date <= aujourd'hui),
--    dont 2 en retard, et 5 sont à venir.
-- ---------------------------------------------------------------------
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (1,  2, 1,  2.60, 6,  2, TRUNC(SYSDATE) + 4);
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (2,  2, 2,  2.36, 1,  1, TRUNC(SYSDATE));
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (3,  2, 3,  2.50, 1,  1, TRUNC(SYSDATE) - 1);
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (4,  2, 4,  2.70, 16, 3, TRUNC(SYSDATE) + 10);
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (5,  2, 5,  1.96, 1,  0, TRUNC(SYSDATE));
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (6,  2, 6,  2.50, 1,  1, TRUNC(SYSDATE) + 1);
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (7,  2, 7,  2.50, 0,  0, TRUNC(SYSDATE));
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (8,  2, 8,  2.42, 6,  2, TRUNC(SYSDATE) - 2);
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (9,  2, 9,  2.50, 1,  1, TRUNC(SYSDATE) + 1);
INSERT INTO CARTE_REVISION (ID, UTILISATEUR_ID, QUESTION_ID, FACILITE, INTERVALLE_JOURS, REPETITIONS, PROCHAINE_DATE) VALUES (10, 2, 10, 2.18, 6,  2, TRUNC(SYSDATE) + 5);

-- 9. HISTORIQUE_REVISION (Amine) : révisions des 6 derniers jours, pour
-- le graphique du tableau de bord et la série de révision.
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (1, 1, SYSTIMESTAMP - INTERVAL '6' DAY, 5, 6);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (2, 2, SYSTIMESTAMP - INTERVAL '1' DAY, 3, 1);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (3, 4, SYSTIMESTAMP - INTERVAL '1' DAY, 4, 16);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (4, 8, SYSTIMESTAMP - INTERVAL '2' DAY, 4, 6);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (5, 10, SYSTIMESTAMP - INTERVAL '2' DAY, 3, 6);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (6, 1, SYSTIMESTAMP - INTERVAL '3' DAY, 5, 1);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (7, 3, SYSTIMESTAMP - INTERVAL '4' DAY, 2, 1);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (8, 6, SYSTIMESTAMP - INTERVAL '5' DAY, 4, 1);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (9, 9, SYSTIMESTAMP - INTERVAL '5' DAY, 4, 1);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (10, 4, SYSTIMESTAMP - INTERVAL '6' DAY, 5, 6);
INSERT INTO HISTORIQUE_REVISION (ID, CARTE_ID, DATE_REVISION, QUALITE, INTERVALLE_JOURS) VALUES (11, 5, SYSTIMESTAMP - INTERVAL '1' DAY, 1, 1);

COMMIT;

-- ---------------------------------------------------------------------
-- 9. Recalage des compteurs IDENTITY
--    Les ID ont été imposés : sans recalage, le prochain INSERT sans ID
--    (celui des packages) recevrait ID = 1 et violerait la clé primaire.
--    START WITH LIMIT VALUE repart de MAX(ID) + 1. Ce sont des ordres
--    DDL : ils valident implicitement, d'où le COMMIT juste avant.
-- ---------------------------------------------------------------------
ALTER TABLE UTILISATEUR    MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE MATIERE        MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE DOCUMENT       MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE CHUNK          MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE FICHE          MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE QCM            MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE QUESTION       MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE CHOIX          MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE TENTATIVE      MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE REPONSE        MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE CARTE_REVISION MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE HISTORIQUE_REVISION MODIFY ID GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);

-- Un ALTER TABLE invalide les objets qui dépendent de la table (triggers,
-- packages) lorsque le script est relancé après leur création. Oracle
-- les recompilerait au prochain usage, mais on les recompile tout de
-- suite pour que le schéma ne montre aucun objet invalide.
-- compile_all => FALSE : seuls les objets invalides sont recompilés.
BEGIN
    DBMS_UTILITY.COMPILE_SCHEMA(schema => USER, compile_all => FALSE);
END;
/

-- ---------------------------------------------------------------------
-- 10. Vérification
-- ---------------------------------------------------------------------
SET FEEDBACK ON
SELECT 'UTILISATEUR' AS TABLE_NOM, COUNT(*) AS NB FROM UTILISATEUR
UNION ALL SELECT 'MATIERE',        COUNT(*) FROM MATIERE
UNION ALL SELECT 'DOCUMENT',       COUNT(*) FROM DOCUMENT
UNION ALL SELECT 'CHUNK',          COUNT(*) FROM CHUNK
UNION ALL SELECT 'FICHE',          COUNT(*) FROM FICHE
UNION ALL SELECT 'QCM',            COUNT(*) FROM QCM
UNION ALL SELECT 'QUESTION',       COUNT(*) FROM QUESTION
UNION ALL SELECT 'CHOIX',          COUNT(*) FROM CHOIX
UNION ALL SELECT 'TENTATIVE',      COUNT(*) FROM TENTATIVE
UNION ALL SELECT 'REPONSE',        COUNT(*) FROM REPONSE
UNION ALL SELECT 'CARTE_REVISION', COUNT(*) FROM CARTE_REVISION
UNION ALL SELECT 'HISTORIQUE_REVISION', COUNT(*) FROM HISTORIQUE_REVISION
UNION ALL SELECT 'Cartes dues aujourd''hui', COUNT(*) FROM CARTE_REVISION WHERE PROCHAINE_DATE <= TRUNC(SYSDATE);

COMMIT;
