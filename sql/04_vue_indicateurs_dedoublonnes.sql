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

-- Controle des chiffres du README (donnees simulees de janvier 2020 a novembre 2026) :
--   6 917 lignes brutes pour 2 322 couples institution-mois, jusqu'a 11 declarations pour un meme mois ;
--   benefice 2024 : 181 971,69 M$ en brut contre 62 744,35 M$ avec une declaration par mois.
-- (Les chiffres 5 000 / 1 676 venaient de la premiere version des donnees, de 2020 a 2024.)

SELECT
    (SELECT COUNT(*) FROM dbo.FACT_Indicateurs_Financiers)  AS Lignes_Brutes,
    (SELECT COUNT(*) FROM dbo.VW_Indicateurs_Mensuels)      AS Couples_Institution_Mois,
    (SELECT MAX(n) FROM (SELECT COUNT(*) AS n FROM dbo.FACT_Indicateurs_Financiers
                         GROUP BY ID_Institution, Annee, Mois) AS g) AS Max_Declarations_Meme_Mois,
    (SELECT SUM(Benefice_Net_USD_M) FROM dbo.FACT_Indicateurs_Financiers WHERE Annee = 2024) AS Benefice_2024_Brut,
    (SELECT SUM(Benefice_Net_USD_M) FROM dbo.VW_Indicateurs_Mensuels     WHERE Annee = 2024) AS Benefice_2024_Dedoublonne;
GO
