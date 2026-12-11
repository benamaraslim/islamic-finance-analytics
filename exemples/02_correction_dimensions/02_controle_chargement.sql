-- ============================================================
-- Démo : dimensions vides dans un entrepôt d'usine d'assemblage
-- Étape 2 : contrôle après chargement, qui arrête l'ETL en cas de problème.
--
-- La procédure vérifie trois choses :
--   1. aucune table DIM_ ou FACT_ n'est vide ;
--   2. chaque table cible contient autant de lignes que son fichier source
--      (compte écrit par SSIS dans etl.Comptage_Source) ;
--   3. chaque valeur des faits existe dans sa dimension (pas d'orphelin).
-- Chaque résultat est journalisé. S'il y a au moins une erreur, la procédure
-- lève une exception (THROW) : la tâche SSIS qui l'appelle échoue,
-- le package s'arrête, et le job SQL Server Agent envoie son alerte.
-- ============================================================

USE DemoUsine_DWH;
GO

CREATE OR ALTER PROCEDURE etl.usp_Controle_Chargement
    @ID_Execution UNIQUEIDENTIFIER = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Resultats TABLE (
        Controle NVARCHAR(100) NOT NULL,
        Objet    NVARCHAR(128) NOT NULL,
        Detail   NVARCHAR(400) NULL,
        Statut   NVARCHAR(10)  NOT NULL
    );

    -- ---------- 1. Nombre exact de lignes de chaque table DIM_ et FACT_ ----------
    CREATE TABLE #Comptes (Nom_Table SYSNAME PRIMARY KEY, Lignes BIGINT NOT NULL);

    DECLARE @t SYSNAME, @sql NVARCHAR(400);
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT t.name
        FROM sys.tables t
        JOIN sys.schemas s ON s.schema_id = t.schema_id
        WHERE s.name = N'dbo' AND (t.name LIKE N'DIM[_]%' OR t.name LIKE N'FACT[_]%');
    OPEN c;
    FETCH NEXT FROM c INTO @t;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @sql = N'INSERT INTO #Comptes SELECT @nom, COUNT_BIG(*) FROM dbo.' + QUOTENAME(@t) + N';';
        EXEC sys.sp_executesql @sql, N'@nom SYSNAME', @nom = @t;
        FETCH NEXT FROM c INTO @t;
    END;
    CLOSE c;
    DEALLOCATE c;

    -- Une dimension qui ne contient que son membre « Inconnu » compte comme vide.
    INSERT INTO @Resultats (Controle, Objet, Detail, Statut)
    SELECT N'Table non vide', Nom_Table,
           CONCAT(Lignes, N' ligne(s)'),
           CASE WHEN Lignes = 0
                  OR (Nom_Table LIKE N'DIM[_]%' AND Lignes <= 1) THEN N'ERREUR'
                ELSE N'OK' END
    FROM #Comptes;

    -- ---------- 2. Lignes chargées = lignes lues dans la source ----------
    IF @ID_Execution IS NOT NULL
    BEGIN
        INSERT INTO @Resultats (Controle, Objet, Detail, Statut)
        SELECT N'Comptage source = cible', s.Table_Cible,
               CONCAT(N'source : ', s.Lignes_Source, N' / cible : ', ISNULL(c.Lignes, 0)),
               CASE WHEN s.Lignes_Source = ISNULL(c.Lignes, -1) THEN N'OK' ELSE N'ERREUR' END
        FROM etl.Comptage_Source s
        LEFT JOIN #Comptes c ON c.Nom_Table = s.Table_Cible
        WHERE s.ID_Execution = @ID_Execution;

        IF NOT EXISTS (SELECT 1 FROM etl.Comptage_Source WHERE ID_Execution = @ID_Execution)
            INSERT INTO @Resultats VALUES (N'Comptage source = cible', N'etl.Comptage_Source',
                                           N'Aucun comptage source reçu pour cette exécution', N'ERREUR');
    END;

    -- ---------- 3. Valeurs des faits absentes des dimensions ----------
    INSERT INTO @Resultats (Controle, Objet, Detail, Statut)
    SELECT N'Orphelins', x.Objet,
           CONCAT(x.Nb, N' valeur(s) sans correspondance'),
           CASE WHEN x.Nb = 0 THEN N'OK' ELSE N'ERREUR' END
    FROM (
        SELECT N'FACT_Production.Poste' AS Objet, COUNT(DISTINCT f.Poste) AS Nb
        FROM dbo.FACT_Production f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Poste d WHERE d.Nom_Poste = f.Poste)
        UNION ALL
        SELECT N'FACT_Production.Equipe', COUNT(DISTINCT f.Equipe)
        FROM dbo.FACT_Production f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Equipe d WHERE d.Nom_Equipe = f.Equipe)
        UNION ALL
        SELECT N'FACT_Production.Operateur', COUNT(DISTINCT f.Operateur)
        FROM dbo.FACT_Production f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Operateur d WHERE d.ID_Operateur = f.Operateur)
        UNION ALL
        SELECT N'FACT_RH.ID_Operateur', COUNT(DISTINCT f.ID_Operateur)
        FROM dbo.FACT_RH f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Operateur d WHERE d.ID_Operateur = f.ID_Operateur)
        UNION ALL
        SELECT N'FACT_Stock.Reference_Piece', COUNT(DISTINCT f.Reference_Piece)
        FROM dbo.FACT_Stock f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Piece d WHERE d.ID_Piece = f.Reference_Piece)
        UNION ALL
        SELECT N'FACT_Livraisons.Marche', COUNT(DISTINCT f.Marche)
        FROM dbo.FACT_Livraisons f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DIM_Marche d WHERE d.Pays = f.Marche)
    ) AS x;

    -- ---------- Journal ----------
    INSERT INTO etl.Journal_Controle (ID_Execution, Controle, Objet, Detail, Statut)
    SELECT @ID_Execution, Controle, Objet, Detail, Statut
    FROM @Resultats;

    SELECT Controle, Objet, Detail, Statut
    FROM @Resultats
    ORDER BY CASE Statut WHEN N'ERREUR' THEN 0 ELSE 1 END, Controle, Objet;

    -- ---------- Arrêt du chargement si au moins une erreur ----------
    IF EXISTS (SELECT 1 FROM @Resultats WHERE Statut = N'ERREUR')
    BEGIN
        DECLARE @message NVARCHAR(2048) =
            N'Chargement arrêté : ' +
            (SELECT STRING_AGG(CONCAT(Controle, N' - ', Objet, N' (', Detail, N')'), N' | ')
             FROM @Resultats WHERE Statut = N'ERREUR');
        THROW 50001, @message, 1;
    END;
END;
GO

-- ============================================================
-- Essais sur la démo
-- ============================================================

-- Essai 1 : avant l'étape 1, les dimensions sont vides -> la procédure doit échouer.
-- (Lancer 00_base_demo.sql, puis ce bloc seul.)
-- EXEC etl.usp_Controle_Chargement;

-- Essai 2 : après l'étape 1, avec des comptages source cohérents -> tout est OK.
DECLARE @exec UNIQUEIDENTIFIER = NEWID();
INSERT INTO etl.Comptage_Source (ID_Execution, Table_Cible, Lignes_Source)
VALUES (@exec, N'FACT_Production', 3000),
       (@exec, N'FACT_RH',         5000),
       (@exec, N'FACT_Stock',      2000),
       (@exec, N'FACT_Livraisons',  800);
EXEC etl.usp_Controle_Chargement @ID_Execution = @exec;
GO

-- Essai 3 : la source annonçait 3 010 lignes de production, la cible n'en a que 3 000
-- -> la procédure doit échouer avec « Comptage source = cible - FACT_Production ».
DECLARE @exec UNIQUEIDENTIFIER = NEWID();
INSERT INTO etl.Comptage_Source (ID_Execution, Table_Cible, Lignes_Source)
VALUES (@exec, N'FACT_Production', 3010);
EXEC etl.usp_Controle_Chargement @ID_Execution = @exec;
GO
