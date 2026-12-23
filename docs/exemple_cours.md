# Les triggers dans Oracle Database

Cours de Bases de données avancées – chapitre 5

<!-- page 1 -->

## 1. Définition et rôle d'un trigger

Un trigger (déclencheur) est un bloc PL/SQL stocké dans la base et associé à une table, une vue, un schéma ou la base elle-même. Il s'exécute automatiquement lorsqu'un événement se produit : un ordre INSERT, UPDATE ou DELETE sur une table, un ordre DDL comme CREATE ou DROP, ou un événement système comme la connexion d'un utilisateur. Contrairement à une procédure, un trigger n'est jamais appelé explicitement : c'est Oracle qui le déclenche.

Les triggers servent principalement à quatre choses. Ils permettent d'abord de faire respecter des règles métier complexes qu'une contrainte CHECK ne peut pas exprimer, par exemple une règle qui dépend d'une autre table. Ils servent ensuite à calculer automatiquement des valeurs dérivées, comme un total ou une date de mise à jour. Ils sont utilisés pour l'audit, c'est-à-dire pour garder une trace de qui a modifié quoi et quand. Enfin, ils permettent de répliquer ou de synchroniser des données entre tables.

Il faut toutefois les utiliser avec modération. Un trigger cache une partie de la logique : un développeur qui lit un simple INSERT ne voit pas forcément qu'un trigger modifie trois autres tables. Une contrainte déclarative (clé étrangère, CHECK, NOT NULL) doit toujours être préférée quand elle suffit, car elle est plus rapide et plus lisible.

## 2. Moment de déclenchement : BEFORE et AFTER

Un trigger DML est défini par son moment de déclenchement. Un trigger BEFORE s'exécute avant que la ligne soit écrite : il peut encore modifier les valeurs de la ligne grâce à la pseudo-variable :NEW, ce qui le rend idéal pour compléter ou corriger une donnée, par exemple mettre une adresse e-mail en minuscules. Un trigger AFTER s'exécute après l'écriture : la ligne est déjà en place, il ne peut plus la modifier, mais il voit l'état final, ce qui convient à l'audit ou à la mise à jour d'une autre table.

Le niveau est le second critère. Un trigger de niveau instruction (sans FOR EACH ROW) s'exécute une seule fois par ordre SQL, même si l'ordre modifie mille lignes. Un trigger de niveau ligne (FOR EACH ROW) s'exécute une fois pour chaque ligne concernée et donne accès aux valeurs :OLD et :NEW de cette ligne. Pour un INSERT, :OLD est vide ; pour un DELETE, c'est :NEW qui est vide.

<!-- page 2 -->

## 3. Prédicats conditionnels et clause WHEN

Un même trigger peut réagir à plusieurs événements, par exemple AFTER INSERT OR UPDATE OR DELETE. Dans son corps, les prédicats INSERTING, UPDATING et DELETING indiquent quel événement l'a déclenché. UPDATING('COLONNE') permet même de savoir si une colonne précise est modifiée. C'est la technique classique pour écrire un seul trigger d'audit par table.

La clause WHEN ajoute une condition sur la ligne : le trigger ne s'exécute que si elle est vraie. Par exemple, WHEN (NEW.STATUT = 'TERMINEE') évite d'exécuter le corps du trigger pour toutes les autres mises à jour. Dans la clause WHEN, on écrit NEW et OLD sans les deux-points.

Exemple d'audit :

```sql
CREATE OR REPLACE TRIGGER trg_audit_document
AFTER INSERT OR UPDATE OR DELETE ON DOCUMENT
FOR EACH ROW
BEGIN
    INSERT INTO JOURNAL_AUDIT (TABLE_NOM, OPERATION, UTILISATEUR)
    VALUES ('DOCUMENT',
            CASE WHEN INSERTING THEN 'INSERT'
                 WHEN UPDATING  THEN 'UPDATE' ELSE 'DELETE' END,
            SYS_CONTEXT('USERENV', 'SESSION_USER'));
END;
```

La fonction SYS_CONTEXT('USERENV', 'SESSION_USER') renvoie le nom de l'utilisateur Oracle connecté. Une application qui partage un seul compte Oracle entre tous ses utilisateurs peut en plus renseigner CLIENT_IDENTIFIER pour retrouver la personne réelle.

## 4. Lever une erreur depuis un trigger

Un trigger BEFORE peut refuser une opération en levant une erreur avec RAISE_APPLICATION_ERROR(code, message). Le code doit être compris entre -20000 et -20999, une plage réservée aux erreurs applicatives. L'ordre SQL qui a déclenché le trigger échoue alors entièrement et ses modifications sont annulées, conformément à l'atomicité des instructions. Le programme appelant reçoit l'erreur ORA-20xxx avec le message choisi, qu'il peut afficher à l'utilisateur.

<!-- page 3 -->

## 5. L'erreur de table mutante ORA-04091

Une table est dite mutante lorsqu'elle est en cours de modification par l'ordre qui a déclenché le trigger. Dans un trigger de niveau ligne, Oracle interdit de lire ou de modifier cette table : toute requête dessus lève l'erreur ORA-04091 « table is mutating, trigger/function may not see it ». La raison est la cohérence : au milieu d'un UPDATE de plusieurs lignes, certaines lignes sont déjà modifiées et d'autres pas, et le résultat d'une requête dépendrait de l'ordre de traitement.

Le cas typique est le recalcul d'un total. Supposons qu'un trigger FOR EACH ROW sur REPONSE veuille recalculer le score de la tentative en comptant les bonnes réponses dans REPONSE : il lit la table en cours de modification et échoue.

La solution moderne est le trigger composé (COMPOUND TRIGGER), disponible depuis Oracle 11g. Il regroupe dans un seul objet plusieurs sections : BEFORE STATEMENT, BEFORE EACH ROW, AFTER EACH ROW et AFTER STATEMENT, qui partagent des variables déclarées en tête. La section AFTER EACH ROW se contente de mémoriser dans une collection les identifiants à recalculer, sans lire la table. La section AFTER STATEMENT, exécutée une fois l'ordre terminé, n'est plus soumise à la restriction : elle peut lire REPONSE et mettre à jour les scores. En plus de corriger l'erreur, cette approche est plus performante, car le recalcul est fait une seule fois par tentative et non une fois par ligne.

## 6. Bonnes pratiques

Un trigger doit rester court : s'il dépasse quelques lignes, il vaut mieux qu'il appelle une procédure d'un package. Il ne doit jamais contenir de COMMIT, car il fait partie de la transaction de l'ordre qui l'a déclenché. Il faut éviter les cascades de triggers qui se déclenchent les uns les autres, difficiles à déboguer. Enfin, on peut désactiver temporairement un trigger avec ALTER TRIGGER nom DISABLE, par exemple pendant un chargement massif de données, puis le réactiver avec ENABLE.
