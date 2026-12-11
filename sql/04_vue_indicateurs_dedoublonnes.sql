-- ============================================================
-- Islamic Finance Analytics (IFA) - Une declaration par institution et par mois
-- La source contient plusieurs declarations pour un meme mois.
-- Regle retenue : on garde la derniere declaration recue (ID_Indicateur le plus grand).
-- ============================================================

USE IFA_DWH;
GO

CREATE OR ALTER VIEW dbo.VW_Indicateurs_Mensuels AS
SELECT *
FROM (
    SELECT
        f.*,
        ROW_NUMBER() OVER (
            PARTITION BY f.ID_Institution, f.Annee, f.Mois
            ORDER BY f.ID_Indicateur DESC
        ) AS Rang_Declaration
    FROM dbo.FACT_Indicateurs_Financiers AS f
) AS x
WHERE x.Rang_Declaration = 1;
GO

-- Controle : 1 676 lignes attendues sur les donnees simulees (contre 5 000 en brut)
SELECT COUNT(*) AS Lignes_Dedoublonnees FROM dbo.VW_Indicateurs_Mensuels;
GO
