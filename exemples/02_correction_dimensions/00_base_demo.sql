-- ============================================================
-- Démo : dimensions vides dans un entrepôt d'usine d'assemblage
-- Étape 0 : créer une base de démonstration sur données synthétiques.
--
-- Reproduit la situation rencontrée : les tables de faits sont remplies,
-- les postes, équipes, opérateurs, pièces et marchés n'y existent qu'en texte,
-- et les 5 tables de dimension sont vides.
-- Schéma simplifié (seules les colonnes utiles à la démo), données 100 % générées.
-- ============================================================

USE master;
GO
IF DB_ID(N'DemoUsine_DWH') IS NOT NULL
BEGIN
    ALTER DATABASE DemoUsine_DWH SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE DemoUsine_DWH;
END;
GO
CREATE DATABASE DemoUsine_DWH COLLATE French_CI_AS;
GO
USE DemoUsine_DWH;
GO
CREATE SCHEMA etl;
GO

-- ------------------------------------------------------------
-- Dimensions (vides au départ)
-- ------------------------------------------------------------
CREATE TABLE dbo.DIM_Poste (
    ID_Poste      INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Nom_Poste     NVARCHAR(50)  NOT NULL UNIQUE,
    Zone          NVARCHAR(50)  NOT NULL,
    Capacite_H    DECIMAL(8,2)  NULL,
    Responsable   NVARCHAR(100) NULL
);

CREATE TABLE dbo.DIM_Equipe (
    ID_Equipe     INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Nom_Equipe    NVARCHAR(20)  NOT NULL UNIQUE,
    Horaire       NVARCHAR(30)  NOT NULL,
    Nb_Operateurs INT           NULL
);

CREATE TABLE dbo.DIM_Operateur (
    ID_Operateur  NVARCHAR(10)  NOT NULL PRIMARY KEY,
    Nom           NVARCHAR(50)  NOT NULL,
    Prenom        NVARCHAR(50)  NOT NULL,
    Poste_Travail NVARCHAR(50)  NOT NULL,
    Equipe        NVARCHAR(20)  NOT NULL,
    Statut        NVARCHAR(20)  NOT NULL DEFAULT N'Actif'
);

CREATE TABLE dbo.DIM_Piece (
    ID_Piece      NVARCHAR(10)  NOT NULL PRIMARY KEY,
    Nom_Piece     NVARCHAR(100) NOT NULL,
    Fournisseur   NVARCHAR(100) NOT NULL,
    Origine       NVARCHAR(50)  NOT NULL,
    Prix_Unitaire DECIMAL(10,2) NULL,
    Stock_Min     INT           NULL,
    Stock_Max     INT           NULL
);

CREATE TABLE dbo.DIM_Marche (
    ID_Marche     INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Pays          NVARCHAR(50)  NOT NULL UNIQUE,
    Region        NVARCHAR(50)  NOT NULL,
    Type_Marche   NVARCHAR(20)  NOT NULL
);

-- ------------------------------------------------------------
-- Faits (les dimensions n'y sont présentes qu'en texte)
-- ------------------------------------------------------------
CREATE TABLE dbo.FACT_Production (
    ID_Production      NVARCHAR(10) NOT NULL PRIMARY KEY,
    [Date]             DATE         NOT NULL,
    Poste              NVARCHAR(50) NOT NULL,
    Equipe             NVARCHAR(20) NOT NULL,
    Operateur          NVARCHAR(10) NOT NULL,
    Marche             NVARCHAR(50) NOT NULL,
    Duree_Assemblage_H DECIMAL(8,2) NULL
);

CREATE TABLE dbo.FACT_RH (
    ID_RH              NVARCHAR(10) NOT NULL PRIMARY KEY,
    ID_Operateur       NVARCHAR(10) NOT NULL,
    Nom                NVARCHAR(50) NOT NULL,
    Prenom             NVARCHAR(50) NOT NULL,
    [Date]             DATE         NOT NULL,
    Equipe             NVARCHAR(20) NOT NULL,
    Poste_Travail      NVARCHAR(50) NOT NULL,
    Heures_Travaillees DECIMAL(8,2) NULL
);

CREATE TABLE dbo.FACT_Stock (
    ID_Stock           NVARCHAR(10)  NOT NULL PRIMARY KEY,
    [Date]             DATE          NOT NULL,
    Reference_Piece    NVARCHAR(10)  NOT NULL,
    Nom_Piece          NVARCHAR(100) NOT NULL,
    Fournisseur        NVARCHAR(100) NOT NULL,
    Origine            NVARCHAR(50)  NOT NULL,
    Prix_Unitaire_TND  DECIMAL(10,2) NULL,
    Stock_Min          INT           NOT NULL,
    Stock_Max          INT           NOT NULL,
    Quantite           INT           NOT NULL
);

CREATE TABLE dbo.FACT_Livraisons (
    ID_Livraison       NVARCHAR(10) NOT NULL PRIMARY KEY,
    [Date]             DATE         NOT NULL,
    Marche             NVARCHAR(50) NOT NULL,
    Nb_Vehicules       INT          NOT NULL
);

-- ------------------------------------------------------------
-- Tables techniques de l'ETL
-- ------------------------------------------------------------
-- Nombre de lignes lues dans chaque fichier source, écrit par SSIS
-- (composant « Nombre de lignes » + tâche SQL) à chaque exécution.
CREATE TABLE etl.Comptage_Source (
    ID_Execution  UNIQUEIDENTIFIER NOT NULL,
    Table_Cible   SYSNAME          NOT NULL,
    Lignes_Source BIGINT           NOT NULL,
    Date_Saisie   DATETIME2(0)     NOT NULL DEFAULT SYSDATETIME(),
    PRIMARY KEY (ID_Execution, Table_Cible)
);

-- Résultat de chaque contrôle, pour garder l'historique.
CREATE TABLE etl.Journal_Controle (
    ID             INT IDENTITY(1,1) PRIMARY KEY,
    ID_Execution   UNIQUEIDENTIFIER NULL,
    Date_Controle  DATETIME2(0)     NOT NULL DEFAULT SYSDATETIME(),
    Controle       NVARCHAR(100)    NOT NULL,
    Objet          NVARCHAR(128)    NOT NULL,
    Detail         NVARCHAR(400)    NULL,
    Statut         NVARCHAR(10)     NOT NULL   -- OK ou ERREUR
);
GO

-- ------------------------------------------------------------
-- Données synthétiques
-- ------------------------------------------------------------
;WITH n AS (
    SELECT TOP (3000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.FACT_Production (ID_Production, [Date], Poste, Equipe, Operateur, Marche, Duree_Assemblage_H)
SELECT
    CONCAT(N'PROD', RIGHT(CONCAT(N'0000', i), 5)),
    DATEADD(DAY, i % 300, '2025-01-01'),
    CHOOSE(1 + i % 6, N'Châssis', N'Moteur', N'Carrosserie', N'Electricité', N'Finition', N'Contrôle Qualité'),
    CHOOSE(1 + i % 3, N'Equipe A', N'Equipe B', N'Equipe C'),
    CONCAT(N'OP', RIGHT(CONCAT(N'00', 1 + i % 50), 3)),
    CHOOSE(1 + i % 7, N'Tunisie', N'Algérie', N'Libye', N'Maroc', N'Sénégal', N'Côte d''Ivoire', N'Cameroun'),
    CAST(2.5 + (i % 20) / 10.0 AS DECIMAL(8,2))
FROM n;

;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
),
o AS (SELECT i, 1 + i % 50 AS op FROM n)
INSERT INTO dbo.FACT_RH (ID_RH, ID_Operateur, Nom, Prenom, [Date], Equipe, Poste_Travail, Heures_Travaillees)
SELECT
    CONCAT(N'RH', RIGHT(CONCAT(N'0000', i), 5)),
    CONCAT(N'OP', RIGHT(CONCAT(N'00', op), 3)),
    CHOOSE(1 + op % 10, N'Amri', N'Ben Salah', N'Chaari', N'Dridi', N'Essid', N'Ferjani', N'Gharbi', N'Hamdi', N'Jebali', N'Khelifi'),
    CHOOSE(1 + (op / 10) % 5, N'Ali', N'Sami', N'Nour', N'Yassine', N'Rania'),
    DATEADD(DAY, i / 50, '2025-01-01'),
    CHOOSE(1 + op % 3, N'Equipe A', N'Equipe B', N'Equipe C'),
    CHOOSE(1 + op % 6, N'Châssis', N'Moteur', N'Carrosserie', N'Electricité', N'Finition', N'Contrôle Qualité'),
    CAST(7 + (i % 3) AS DECIMAL(8,2))
FROM o;

;WITH n AS (
    SELECT TOP (2000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
),
p AS (SELECT i, 1 + i % 20 AS pc FROM n)
INSERT INTO dbo.FACT_Stock (ID_Stock, [Date], Reference_Piece, Nom_Piece, Fournisseur, Origine,
                            Prix_Unitaire_TND, Stock_Min, Stock_Max, Quantite)
SELECT
    CONCAT(N'STK', RIGHT(CONCAT(N'0000', i), 5)),
    DATEADD(DAY, i % 300, '2025-01-01'),
    CONCAT(N'P', RIGHT(CONCAT(N'00', pc), 3)),
    CONCAT(N'Pièce ', pc),
    CHOOSE(1 + pc % 4, N'Fournisseur Nord', N'Fournisseur Sud', N'Fournisseur Est', N'Fournisseur Ouest'),
    CHOOSE(1 + pc % 3, N'Local', N'Importé Europe', N'Importé Asie'),
    CAST(50 + pc * 12.5 AS DECIMAL(10,2)),
    10 * pc,
    50 * pc,
    1 + i % 40
FROM p;

;WITH n AS (
    SELECT TOP (800) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.FACT_Livraisons (ID_Livraison, [Date], Marche, Nb_Vehicules)
SELECT
    CONCAT(N'LIV', RIGHT(CONCAT(N'0000', i), 5)),
    DATEADD(DAY, i % 300, '2025-01-01'),
    CHOOSE(1 + i % 7, N'Tunisie', N'Algérie', N'Libye', N'Maroc', N'Sénégal', N'Côte d''Ivoire', N'Cameroun'),
    1 + i % 12
FROM n;
GO

-- État de départ : faits remplis, dimensions vides
SELECT 'FACT_Production' AS [Table], COUNT(*) AS Lignes FROM dbo.FACT_Production UNION ALL
SELECT 'FACT_RH',         COUNT(*) FROM dbo.FACT_RH         UNION ALL
SELECT 'FACT_Stock',      COUNT(*) FROM dbo.FACT_Stock      UNION ALL
SELECT 'FACT_Livraisons', COUNT(*) FROM dbo.FACT_Livraisons UNION ALL
SELECT 'DIM_Poste',       COUNT(*) FROM dbo.DIM_Poste       UNION ALL
SELECT 'DIM_Equipe',      COUNT(*) FROM dbo.DIM_Equipe      UNION ALL
SELECT 'DIM_Operateur',   COUNT(*) FROM dbo.DIM_Operateur   UNION ALL
SELECT 'DIM_Piece',       COUNT(*) FROM dbo.DIM_Piece       UNION ALL
SELECT 'DIM_Marche',      COUNT(*) FROM dbo.DIM_Marche;
GO
