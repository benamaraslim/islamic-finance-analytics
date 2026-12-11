-- ============================================================
-- Démo : dimensions vides dans un entrepôt d'usine d'assemblage
-- Étape 1 : remplir les 5 dimensions à partir des valeurs des tables de faits.
--
-- Principes :
--   - ensembliste (pas de boucle) et rejouable : on n'insère que ce qui manque ;
--   - une valeur peut venir de plusieurs tables de faits : on les réunit ;
--   - si un opérateur ou une pièce a des attributs différents selon les lignes,
--     on garde la version la plus récente ;
--   - un membre « Inconnu » par dimension, pour les faits sans correspondance ;
--   - tout ou rien : une transaction, annulée à la moindre erreur.
-- ============================================================

USE DemoUsine_DWH;
GO

SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;

    -- ---------- Membres « Inconnu » ----------
    IF NOT EXISTS (SELECT 1 FROM dbo.DIM_Poste WHERE ID_Poste = -1)
    BEGIN
        SET IDENTITY_INSERT dbo.DIM_Poste ON;
        INSERT INTO dbo.DIM_Poste (ID_Poste, Nom_Poste, Zone) VALUES (-1, N'Inconnu', N'Inconnu');
        SET IDENTITY_INSERT dbo.DIM_Poste OFF;
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.DIM_Equipe WHERE ID_Equipe = -1)
    BEGIN
        SET IDENTITY_INSERT dbo.DIM_Equipe ON;
        INSERT INTO dbo.DIM_Equipe (ID_Equipe, Nom_Equipe, Horaire) VALUES (-1, N'Inconnu', N'Inconnu');
        SET IDENTITY_INSERT dbo.DIM_Equipe OFF;
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.DIM_Marche WHERE ID_Marche = -1)
    BEGIN
        SET IDENTITY_INSERT dbo.DIM_Marche ON;
        INSERT INTO dbo.DIM_Marche (ID_Marche, Pays, Region, Type_Marche) VALUES (-1, N'Inconnu', N'Inconnu', N'Inconnu');
        SET IDENTITY_INSERT dbo.DIM_Marche OFF;
    END;

    -- ---------- 1. DIM_Poste : postes cités dans la production et les RH ----------
    INSERT INTO dbo.DIM_Poste (Nom_Poste, Zone)
    SELECT v.Nom_Poste, N'À renseigner'
    FROM (
        SELECT Poste         AS Nom_Poste FROM dbo.FACT_Production
        UNION
        SELECT Poste_Travail             FROM dbo.FACT_RH
    ) AS v
    WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Poste d WHERE d.Nom_Poste = v.Nom_Poste);

    -- ---------- 2. DIM_Equipe ----------
    INSERT INTO dbo.DIM_Equipe (Nom_Equipe, Horaire)
    SELECT v.Nom_Equipe, N'À renseigner'
    FROM (
        SELECT Equipe AS Nom_Equipe FROM dbo.FACT_Production
        UNION
        SELECT Equipe              FROM dbo.FACT_RH
    ) AS v
    WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Equipe d WHERE d.Nom_Equipe = v.Nom_Equipe);

    -- Nombre d'opérateurs par équipe, calculé depuis les RH
    UPDATE e
    SET    Nb_Operateurs = x.Nb
    FROM   dbo.DIM_Equipe e
    JOIN  (SELECT Equipe, COUNT(DISTINCT ID_Operateur) AS Nb FROM dbo.FACT_RH GROUP BY Equipe) x
           ON x.Equipe = e.Nom_Equipe;

    -- ---------- 3. DIM_Operateur : version la plus récente de chaque opérateur ----------
    ;WITH dernier AS (
        SELECT ID_Operateur, Nom, Prenom, Poste_Travail, Equipe,
               ROW_NUMBER() OVER (PARTITION BY ID_Operateur ORDER BY [Date] DESC, ID_RH DESC) AS rn
        FROM dbo.FACT_RH
    )
    INSERT INTO dbo.DIM_Operateur (ID_Operateur, Nom, Prenom, Poste_Travail, Equipe)
    SELECT ID_Operateur, Nom, Prenom, Poste_Travail, Equipe
    FROM dernier
    WHERE rn = 1
      AND NOT EXISTS (SELECT 1 FROM dbo.DIM_Operateur d WHERE d.ID_Operateur = dernier.ID_Operateur);

    -- Opérateurs présents en production mais absents des RH : créés comme « à compléter »
    INSERT INTO dbo.DIM_Operateur (ID_Operateur, Nom, Prenom, Poste_Travail, Equipe, Statut)
    SELECT DISTINCT p.Operateur, N'À compléter', N'À compléter', p.Poste, p.Equipe, N'À vérifier'
    FROM dbo.FACT_Production p
    WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Operateur d WHERE d.ID_Operateur = p.Operateur);

    -- ---------- 4. DIM_Piece : dernière fiche connue de chaque pièce ----------
    ;WITH dernier AS (
        SELECT Reference_Piece, Nom_Piece, Fournisseur, Origine, Prix_Unitaire_TND, Stock_Min, Stock_Max,
               ROW_NUMBER() OVER (PARTITION BY Reference_Piece ORDER BY [Date] DESC, ID_Stock DESC) AS rn
        FROM dbo.FACT_Stock
    )
    INSERT INTO dbo.DIM_Piece (ID_Piece, Nom_Piece, Fournisseur, Origine, Prix_Unitaire, Stock_Min, Stock_Max)
    SELECT Reference_Piece, Nom_Piece, Fournisseur, Origine, Prix_Unitaire_TND, Stock_Min, Stock_Max
    FROM dernier
    WHERE rn = 1
      AND NOT EXISTS (SELECT 1 FROM dbo.DIM_Piece d WHERE d.ID_Piece = dernier.Reference_Piece);

    -- ---------- 5. DIM_Marche : pays de production et de livraison ----------
    INSERT INTO dbo.DIM_Marche (Pays, Region, Type_Marche)
    SELECT
        v.Pays,
        CASE WHEN v.Pays IN (N'Tunisie', N'Algérie', N'Libye', N'Maroc', N'Egypte', N'Mauritanie')
             THEN N'Afrique du Nord' ELSE N'Afrique subsaharienne' END,
        CASE WHEN v.Pays = N'Tunisie' THEN N'Local' ELSE N'Export' END
    FROM (
        SELECT Marche AS Pays FROM dbo.FACT_Production
        UNION
        SELECT Marche         FROM dbo.FACT_Livraisons
    ) AS v
    WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Marche d WHERE d.Pays = v.Pays);

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

-- Résultat attendu sur la démo : 6 postes, 3 équipes, 50 opérateurs, 20 pièces, 7 marchés
-- (+ 1 membre « Inconnu » pour les postes, équipes et marchés)
SELECT 'DIM_Poste' AS [Table], COUNT(*) AS Lignes FROM dbo.DIM_Poste     UNION ALL
SELECT 'DIM_Equipe',           COUNT(*)          FROM dbo.DIM_Equipe    UNION ALL
SELECT 'DIM_Operateur',        COUNT(*)          FROM dbo.DIM_Operateur UNION ALL
SELECT 'DIM_Piece',            COUNT(*)          FROM dbo.DIM_Piece     UNION ALL
SELECT 'DIM_Marche',           COUNT(*)          FROM dbo.DIM_Marche;
GO
