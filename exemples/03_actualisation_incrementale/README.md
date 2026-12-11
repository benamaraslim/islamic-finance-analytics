# Actualisation incrémentielle sur une grosse table de faits

Sur une table de plusieurs centaines de millions de lignes, relire tout l'historique à chaque actualisation coûte du temps et de l'argent, alors que seules les dernières semaines changent. L'actualisation incrémentielle découpe la table en partitions par période et ne recharge que les plus récentes. Ce dossier montre comment je la mets en place, comment je vérifie qu'elle fonctionne vraiment, et comment je traite les lignes en retard et les suppressions.

## Côté SQL Server

`01_preparation_sql_server.sql` crée une table de transactions synthétiques (2 millions de lignes sur 3 ans) avec un index columnstore. Trois colonnes comptent : `Date_Transaction`, la date métier qui sert à découper les partitions ; `Date_Maj`, la date de dernière modification de la ligne ; et `Est_Supprime`, pour les suppressions logiques. Power BI lit une vue qui exclut les lignes supprimées.

## Le filtre RangeStart et RangeEnd

`02_requete_power_query.pq` contient la requête Power Query. Le filtre s'écrit avec la borne de début incluse et la borne de fin exclue (`>= RangeStart and < RangeEnd`) : sinon, une ligne qui tombe pile sur la limite serait chargée dans deux partitions. La colonne filtrée a le même type que les paramètres (Date/Heure), pour ne pas avoir à la convertir. Une conversion de colonne empêcherait SQL Server d'exécuter le filtre. Si la date est stockée en type Date ou en clé entière AAAAMMJJ, ce sont les paramètres qu'on convertit, jamais la colonne. Les deux variantes sont dans le fichier.

La politique que je propose : 3 ans d'historique, 3 mois actualisés à chaque fois, et la détection des modifications sur `Date_Maj`. Dans ces 3 mois, Power BI ne recharge que les mois où une ligne a changé.

## Vérifier que le filtre est replié

Si le filtre n'est pas exécuté par SQL Server, chaque partition relit la table entière, et l'actualisation incrémentielle coûte plus cher que l'actualisation complète. Je le vérifie de trois façons, décrites dans `03_verifier_repli.sql` :

1. dans Power Query, « Afficher la requête native » doit être disponible sur la dernière étape et montrer un WHERE avec les deux dates ;
2. les diagnostics de requête de Power Query montrent la requête SQL réellement envoyée ;
3. côté SQL Server, après une actualisation, la requête sur `sys.dm_exec_query_stats` montre ce qui a été exécuté et combien de lignes ont été lues. On doit voir le WHERE, et un nombre de lignes limité à la période.

## Les lignes en retard

Une transaction d'il y a trois semaines qui arrive aujourd'hui est insérée avec sa vraie date métier. Elle tombe dans la fenêtre des 3 mois, et `Date_Maj` signale que son mois a changé : la partition est rechargée à la prochaine actualisation, sans rien faire de plus.

Pour une ligne plus ancienne que la fenêtre, l'ETL note le mois concerné dans `etl.Mois_A_Rafraichir`. On recharge ensuite cette partition précise par le point de terminaison XMLA, avec une commande comme `04_rafraichir_partition.json`, lancée depuis SSMS, Tabular Editor ou un script PowerShell. Power BI nomme les partitions selon la période : `2024` pour une année, `2025Q3` pour un trimestre, `2025Q4M10` pour un mois. Sans XMLA (licence Pro), je planifie une actualisation complète de la table, par exemple le week-end, pour rattraper ces cas.

## Les suppressions

L'actualisation incrémentielle ne voit pas une ligne supprimée physiquement : la partition qui la contenait n'a aucune raison d'être rechargée, et la ligne reste dans Power BI. Je ne fais donc jamais de DELETE sur la table de faits. La procédure `etl.usp_Supprimer_Transaction` marque la ligne comme supprimée, met à jour `Date_Maj` et note le mois concerné dans `etl.Mois_A_Rafraichir`. La vue lue par Power BI exclut ces lignes.

Pour les suppressions, je ne compte pas sur la détection des modifications, même dans la fenêtre des 3 mois. Power BI compare la date `Date_Maj` la plus récente de chaque partition, telle que la vue la renvoie. Or la ligne supprimée n'apparaît plus dans la vue : si c'était la plus récente de son mois, cette date ne bouge pas, et le mois n'est pas rechargé. Chaque suppression passe donc par l'actualisation ciblée de son mois, comme les retards anciens. Une fois la partition rechargée, la ligne correspondante de `etl.Mois_A_Rafraichir` passe à `Traite = 1`.
