-- ============================================================
-- Actualisation incrémentielle Power BI sur une grosse table de faits
-- Étape 1 : préparer la table côté SQL Server.
--
-- Exemple sur une table de transactions (format proche du projet transferts
-- d'argent), données synthétiques. Trois colonnes comptent :
--   Date_Transaction : date métier, utilisée pour découper les partitions ;
--   Date_Maj         : date de dernière modification de la ligne, utilisée pour
--                      « Détecter les modifications de données » ;
--   Est_Supprime     : suppression logique, pour que les suppressions remontent.
-- ============================================================

USE IFA_DWH;   -- ou la base de démonstration de votre choix
GO
IF SCHEMA_ID(N'etl') IS NULL EXEC (N'CREATE SCHEMA etl');
GO

DROP TABLE IF EXISTS dbo.FACT_Transactions_Demo;
GO

CREATE TABLE dbo.FACT_Transactions_Demo (
    ID_Transaction   BIGINT        NOT NULL,
    Date_Transaction DATETIME2(0)  NOT NULL,
    ID_Agence        INT           NOT NULL,
    ID_Produit       INT           NOT NULL,
    Montant_USD      DECIMAL(18,2) NOT NULL,
    Commission_USD   DECIMAL(18,2) NOT NULL,
    Date_Maj         DATETIME2(0)  NOT NULL CONSTRAINT DF_Trx_Date_Maj  DEFAULT SYSUTCDATETIME(),
    Est_Supprime     BIT           NOT NULL CONSTRAINT DF_Trx_Supprime  DEFAULT 0,
    CONSTRAINT PK_Transactions_Demo PRIMARY KEY NONCLUSTERED (ID_Transaction)
);
GO

-- Index columnstore : compression et lecture rapide des grandes plages de dates.
-- Les données étant chargées dans l'ordre des dates, SQL Server peut ignorer
-- les segments hors de la période demandée par chaque partition Power BI.
CREATE CLUSTERED COLUMNSTORE INDEX CCI_Transactions_Demo
    ON dbo.FACT_Transactions_Demo;
GO

-- Données synthétiques : 2 millions de transactions sur 3 ans
;WITH n AS (
    SELECT TOP (2000000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b CROSS JOIN sys.all_objects c
)
INSERT INTO dbo.FACT_Transactions_Demo
    (ID_Transaction, Date_Transaction, ID_Agence, ID_Produit, Montant_USD, Commission_USD, Date_Maj)
SELECT
    i,
    DATEADD(MINUTE, CAST(i % 1576800 AS INT), '2023-01-01'),
    1 + i % 30,
    1 + i % 23,
    CAST(10 + (i * 37) % 5000 AS DECIMAL(18,2)),
    CAST(((10 + (i * 37) % 5000) * 0.015) AS DECIMAL(18,2)),
    DATEADD(MINUTE, CAST(i % 1576800 AS INT), '2023-01-01')
FROM n;
GO

-- ------------------------------------------------------------
-- Mois à recharger : l'ETL note ici chaque mois touché par une ligne en retard
-- ou une suppression. Sert pour les mois sortis de la fenêtre d'actualisation.
-- ------------------------------------------------------------
DROP TABLE IF EXISTS etl.Mois_A_Rafraichir;
CREATE TABLE etl.Mois_A_Rafraichir (
    Table_Cible   SYSNAME      NOT NULL,
    Mois          DATE         NOT NULL,      -- premier jour du mois
    Motif         NVARCHAR(20) NOT NULL,      -- Retard ou Suppression
    Date_Demande  DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    Traite        BIT          NOT NULL DEFAULT 0,
    PRIMARY KEY (Table_Cible, Mois, Motif, Date_Demande)
);
GO

-- ------------------------------------------------------------
-- Lignes en retard : une transaction d'il y a 4 mois arrive aujourd'hui.
-- L'ETL l'insère avec sa vraie date métier ; Date_Maj prend la date du jour,
-- et le mois concerné est noté s'il est plus ancien que la fenêtre (3 mois).
-- ------------------------------------------------------------
DECLARE @date_metier DATETIME2(0) = DATEADD(MONTH, -4, SYSUTCDATETIME());

INSERT INTO dbo.FACT_Transactions_Demo
    (ID_Transaction, Date_Transaction, ID_Agence, ID_Produit, Montant_USD, Commission_USD)
VALUES (9000001, @date_metier, 5, 3, 250.00, 3.75);

IF @date_metier < DATEADD(MONTH, -3, SYSUTCDATETIME())
    INSERT INTO etl.Mois_A_Rafraichir (Table_Cible, Mois, Motif)
    VALUES (N'FACT_Transactions_Demo', DATEFROMPARTS(YEAR(@date_metier), MONTH(@date_metier), 1), N'Retard');
GO

-- ------------------------------------------------------------
-- Suppressions : on ne fait jamais de DELETE physique sur la table de faits.
-- On marque la ligne et on met à jour Date_Maj, pour que Power BI recharge
-- la partition concernée.
-- ------------------------------------------------------------
CREATE OR ALTER PROCEDURE etl.usp_Supprimer_Transaction
    @ID_Transaction BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @date_metier DATETIME2(0);

    UPDATE dbo.FACT_Transactions_Demo
    SET    Est_Supprime  = 1,
           Date_Maj      = SYSUTCDATETIME(),
           @date_metier  = Date_Transaction
    WHERE  ID_Transaction = @ID_Transaction
      AND  Est_Supprime   = 0;

    IF @date_metier IS NOT NULL
        INSERT INTO etl.Mois_A_Rafraichir (Table_Cible, Mois, Motif)
        VALUES (N'FACT_Transactions_Demo',
                DATEFROMPARTS(YEAR(@date_metier), MONTH(@date_metier), 1),
                N'Suppression');
END;
GO

-- Vue lue par Power BI : les lignes supprimées en sont exclues.
-- Le filtre RangeStart / RangeEnd de Power Query s'ajoute à cette vue
-- et reste replié vers SQL Server.
CREATE OR ALTER VIEW dbo.VW_Transactions_PowerBI AS
SELECT ID_Transaction, Date_Transaction, ID_Agence, ID_Produit,
       Montant_USD, Commission_USD, Date_Maj
FROM   dbo.FACT_Transactions_Demo
WHERE  Est_Supprime = 0;
GO
