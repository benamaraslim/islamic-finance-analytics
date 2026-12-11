-- ============================================================
-- Islamic Finance Analytics (IFA) - Controles qualite apres chargement
-- A lancer apres les 4 packages SSIS.
-- Donnees 100 % simulees.
-- ============================================================

USE IFA_DWH;
GO

-- 1. Volumetrie : chaque table doit etre remplie
SELECT 'DIM_Institutions'            AS [Table], COUNT(*) AS Lignes FROM DIM_Institutions            UNION ALL
SELECT 'DIM_Produits_Islamiques',               COUNT(*)          FROM DIM_Produits_Islamiques     UNION ALL
SELECT 'DIM_Pays',                              COUNT(*)          FROM DIM_Pays                    UNION ALL
SELECT 'DIM_Devises',                           COUNT(*)          FROM DIM_Devises                 UNION ALL
SELECT 'DIM_Calendrier',                        COUNT(*)          FROM DIM_Calendrier              UNION ALL
SELECT 'FACT_Indicateurs_Financiers',           COUNT(*)          FROM FACT_Indicateurs_Financiers UNION ALL
SELECT 'FACT_Produits_Islamiques',              COUNT(*)          FROM FACT_Produits_Islamiques    UNION ALL
SELECT 'FACT_Taux_Change',                      COUNT(*)          FROM FACT_Taux_Change;
GO

-- 2. Grain : une seule declaration par institution et par mois attendue
--    Resultat sur les donnees simulees : 1 676 couples institution-mois
--    pour 5 000 lignes, donc plusieurs declarations pour un meme mois.
SELECT
    ID_Institution,
    Annee,
    Mois,
    COUNT(*)                    AS Nb_Declarations,
    MIN(Benefice_Net_USD_M)     AS Benefice_Min,
    MAX(Benefice_Net_USD_M)     AS Benefice_Max
FROM FACT_Indicateurs_Financiers
GROUP BY ID_Institution, Annee, Mois
HAVING COUNT(*) > 1
ORDER BY Nb_Declarations DESC, ID_Institution, Annee, Mois;
GO

-- 3. Completude : mois sans declaration (30 institutions x 60 mois = 1 800 attendus)
WITH Mois AS (
    SELECT DISTINCT Annee, Mois FROM FACT_Indicateurs_Financiers
),
Attendu AS (
    SELECT i.ID_Institution, m.Annee, m.Mois
    FROM DIM_Institutions i CROSS JOIN Mois m
)
SELECT a.ID_Institution, a.Annee, a.Mois
FROM Attendu a
LEFT JOIN FACT_Indicateurs_Financiers f
       ON f.ID_Institution = a.ID_Institution
      AND f.Annee = a.Annee
      AND f.Mois  = a.Mois
WHERE f.ID_Institution IS NULL
ORDER BY a.ID_Institution, a.Annee, a.Mois;
GO

-- 4. Coherence du ROA fourni : ROA_Pct = Benefice / Actifs x 100 (ratio mensuel)
SELECT TOP (20)
    ID_Indicateur,
    ROA_Pct,
    CAST(100.0 * Benefice_Net_USD_M / NULLIF(Total_Actifs_USD_M, 0) AS DECIMAL(10,4)) AS ROA_Recalcule,
    ABS(ROA_Pct - 100.0 * Benefice_Net_USD_M / NULLIF(Total_Actifs_USD_M, 0))         AS Ecart
FROM FACT_Indicateurs_Financiers
ORDER BY Ecart DESC;
GO

-- 5. Accents : verifie que les pays sont lus en UTF-8 (pas de "KoweÃ¯t")
SELECT DISTINCT Pays
FROM FACT_Indicateurs_Financiers
WHERE Pays LIKE N'%Ã%';
GO
