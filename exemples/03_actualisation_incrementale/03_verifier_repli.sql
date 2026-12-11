-- ============================================================
-- Actualisation incrémentielle Power BI
-- Étape 3 : vérifier que le filtre RangeStart / RangeEnd est bien replié
-- (query folding), c'est-à-dire exécuté par SQL Server et non par Power BI.
--
-- Trois vérifications, de la plus rapide à la plus sûre :
--
-- 1. Dans Power Query : clic droit sur la dernière étape > « Afficher la requête native ».
--    L'option doit être disponible, et la requête doit contenir un WHERE avec
--    les deux dates. Si l'option est grisée, une étape casse le repli :
--    remonter les étapes une à une pour trouver laquelle.
--
-- 2. Dans Power Query : Outils > Diagnostics de requête > Démarrer le diagnostic,
--    actualiser l'aperçu, arrêter. Le détail montre la requête SQL envoyée.
--
-- 3. Côté SQL Server, après une actualisation dans Power BI Desktop :
--    la requête ci-dessous montre ce qui a réellement été exécuté.
--    On doit voir un WHERE sur Date_Transaction avec les deux bornes,
--    et un nombre de lignes lues limité à la période, pas à toute la table.
-- ============================================================

SELECT TOP (10)
    qs.last_execution_time,
    qs.execution_count,
    qs.last_rows                              AS lignes_renvoyees,
    qs.last_logical_reads                     AS lectures_logiques,
    qs.last_elapsed_time / 1000               AS duree_ms,
    SUBSTRING(st.text, 1, 4000)               AS requete
FROM sys.dm_exec_query_stats AS qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) AS st
WHERE st.text LIKE N'%VW_Transactions_PowerBI%'
  AND st.text NOT LIKE N'%dm_exec_query_stats%'
ORDER BY qs.last_execution_time DESC;

-- Ce qu'on attend (forme simplifiée de la requête envoyée par Power BI) :
--   select [_].[ID_Transaction], ... from [dbo].[VW_Transactions_PowerBI] as [_]
--   where [_].[Date_Transaction] >= convert(datetime2, '2025-09-01 00:00:00')
--     and [_].[Date_Transaction] <  convert(datetime2, '2025-10-01 00:00:00')
--
-- Si on voit au contraire un simple « select * from [dbo].[VW_Transactions_PowerBI] »
-- sans WHERE, le filtre n'est pas replié : chaque partition relit toute la table,
-- et l'actualisation incrémentielle coûte plus cher que l'actualisation complète.

-- Contrôle complémentaire : combien de lignes chaque mois devrait contenir.
-- À comparer avec le nombre de lignes de chaque partition dans le service
-- (SSMS ou Tabular Editor connectés au point de terminaison XMLA).
SELECT
    DATEFROMPARTS(YEAR(Date_Transaction), MONTH(Date_Transaction), 1) AS Mois,
    COUNT_BIG(*)                                                      AS Lignes
FROM dbo.VW_Transactions_PowerBI
GROUP BY DATEFROMPARTS(YEAR(Date_Transaction), MONTH(Date_Transaction), 1)
ORDER BY Mois;
