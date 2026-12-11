# Dimensions vides : la correction et le contrôle qui l'aurait évitée

C'est le cas que j'ai décrit dans mes réponses : dans l'entrepôt d'une usine d'assemblage, tous les packages SSIS finissaient en succès, mais les tables de dimension étaient vides. Les postes, les équipes, les opérateurs, les pièces et les marchés n'existaient qu'en texte dans les tables de faits. Ce dossier reproduit le problème sur des données synthétiques, le corrige, puis ajoute le contrôle qui aurait arrêté le chargement dès le premier jour.

## Les scripts

`00_base_demo.sql` crée une base de démonstration, `DemoUsine_DWH`, avec quatre tables de faits remplies (10 800 lignes générées) et cinq dimensions vides. C'est la situation de départ.

`01_remplir_dimensions.sql` remplit les cinq dimensions à partir des valeurs trouvées dans les faits. Le script est ensembliste et peut être relancé sans créer de doublons : il n'insère que ce qui manque. Quand une même valeur apparaît dans plusieurs tables de faits, il les réunit. Quand un opérateur ou une pièce a des attributs différents selon les lignes, il garde la version la plus récente. Il crée aussi un membre « Inconnu » par dimension, et tout se fait dans une seule transaction : en cas d'erreur, rien n'est écrit. Résultat sur la démo : 6 postes, 3 équipes, 50 opérateurs, 20 pièces et 7 marchés.

`02_controle_chargement.sql` crée la procédure `etl.usp_Controle_Chargement`. Elle vérifie trois choses après chaque chargement :

- aucune table de faits n'est vide, et aucune dimension ne se limite à son membre « Inconnu » ;
- chaque table contient exactement le nombre de lignes lues dans son fichier source ;
- chaque valeur des faits existe bien dans sa dimension.

Chaque résultat est enregistré dans `etl.Journal_Controle`. S'il y a au moins une erreur, la procédure lève une exception avec la liste des problèmes. Le script se termine par trois essais : dimensions vides (échec attendu), chargement correct (succès), et source annonçant 10 lignes de plus que la cible (échec attendu).

## Le branchement dans SSIS

Dans chaque package de faits, un composant « Nombre de lignes » compte les lignes lues dans le fichier et les stocke dans une variable. Une tâche SQL écrit ensuite ce compte dans `etl.Comptage_Source`, avec l'identifiant de l'exécution (`System::ExecutionInstanceGUID`).

À la fin du package maître, une dernière tâche SQL lance :

```sql
EXEC etl.usp_Controle_Chargement @ID_Execution = ?;
```

Si la procédure lève son exception, la tâche échoue, le package s'arrête (FailPackageOnFailure à True), et le job SQL Server Agent envoie son alerte. L'actualisation Power BI, planifiée après le job, ne part pas sur des données incomplètes.

## Ce que j'en retiens

Un package qui finit en vert prouve seulement qu'il n'y a pas eu d'erreur technique. Il ne prouve pas que les bonnes données sont arrivées. Le contrôle des volumes et des orphelins coûte quelques secondes, et il aurait fait échouer le tout premier chargement de ce projet, au lieu de laisser le problème apparaître dans Power BI.
