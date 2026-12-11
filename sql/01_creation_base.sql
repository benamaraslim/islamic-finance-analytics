-- Islamic Finance Analytics : création de la base IFA_DWH
-- Crée les tables, puis remplit les dimensions qui ne viennent pas des fichiers
-- (calendrier 2020-2026, pays, produits). Les tables de faits sont chargées par SSIS.
IF DB_ID(N'IFA_DWH') IS NULL CREATE DATABASE IFA_DWH;
GO
USE IFA_DWH;
GO
DROP TABLE IF EXISTS dbo.FACT_Indicateurs_Financiers, dbo.FACT_Produits_Islamiques, dbo.FACT_Taux_Change,
                     dbo.DIM_Institutions, dbo.DIM_Pays, dbo.DIM_Produits_Islamiques, dbo.DIM_Calendrier;
GO
CREATE TABLE dbo.DIM_Institutions (
    ID_Institution varchar(10) NOT NULL PRIMARY KEY, Nom_Institution nvarchar(100), Pays nvarchar(50),
    Region nvarchar(50), Type_Institution nvarchar(50), Annee_Creation int,
    Total_Actifs_USD_M numeric(18,2), Capital_USD_M numeric(18,2), Notation_Sharia varchar(10), Statut nvarchar(20));
CREATE TABLE dbo.DIM_Pays (
    ID_Pays varchar(3) NOT NULL PRIMARY KEY, Nom_Pays nvarchar(50), Region nvarchar(50),
    Continent nvarchar(30), Devise varchar(5), Langue nvarchar(30));
CREATE TABLE dbo.DIM_Produits_Islamiques (
    Code_Type nvarchar(10) NOT NULL PRIMARY KEY, Nom_Produit nvarchar(50), Type_Produit nvarchar(30),
    Categorie nvarchar(30), Description nvarchar(100), Duree_Min_Mois int, Duree_Max_Mois int, Taux_Profit_Ref numeric(8,2));
CREATE TABLE dbo.DIM_Calendrier (
    ID_Date int NOT NULL PRIMARY KEY, Date_Val date NOT NULL UNIQUE, Annee int, Mois_Num int,
    Mois_Nom nvarchar(20), Trimestre nvarchar(5), Semestre nvarchar(5), Annee_Mois char(7));
CREATE TABLE dbo.FACT_Indicateurs_Financiers (
    ID_Indicateur nvarchar(10) NOT NULL PRIMARY KEY, ID_Institution nvarchar(10), Annee int, Mois int, Trimestre nvarchar(5),
    Date_Val date, Total_Actifs_USD_M numeric(18,2), Revenus_USD_M numeric(18,2), Benefice_Net_USD_M numeric(18,2),
    Charges_USD_M numeric(18,2), ROA_Pct numeric(10,4), ROE_Pct numeric(10,4), Ratio_Adequation_Capital_Pct numeric(8,2),
    Ratio_Liquidite_Pct numeric(8,2), Ratio_NPF_Pct numeric(8,2), Ratio_Cout_Revenu_Pct numeric(8,2),
    Croissance_Actifs_Pct numeric(8,2), Notation_Sharia nvarchar(10), Canal_Distribution nvarchar(30), Statut nvarchar(20));
CREATE TABLE dbo.FACT_Produits_Islamiques (
    ID_Produit nvarchar(10) NOT NULL PRIMARY KEY, ID_Institution nvarchar(10), Code_Type nvarchar(10), Annee int, Mois int,
    Trimestre nvarchar(5), Date_Emission date, Volume_USD_M numeric(18,2), Nb_Contrats int, Taux_Profit_Pct numeric(8,4),
    Secteur nvarchar(50), Canal nvarchar(30), Notation_Sharia nvarchar(10), Statut nvarchar(20));
CREATE TABLE dbo.FACT_Taux_Change (
    ID_Taux int IDENTITY(1,1) PRIMARY KEY, Annee int, Mois int, Devise_Source nvarchar(5), Devise_Cible nvarchar(5),
    Taux numeric(18,6), Variation_Pct numeric(8,4), Date_Val date);
GO
-- Calendrier : un jour par ligne, du 1er janvier 2020 au 31 décembre 2026
WITH j AS (SELECT CAST('20200101' AS date) AS d UNION ALL SELECT DATEADD(day,1,d) FROM j WHERE d < '20261231')
INSERT INTO dbo.DIM_Calendrier
SELECT YEAR(d)*10000+MONTH(d)*100+DAY(d), d, YEAR(d), MONTH(d),
       CHOOSE(MONTH(d),N'Janvier',N'Fevrier',N'Mars',N'Avril',N'Mai',N'Juin',N'Juillet',N'Aout',N'Septembre',N'Octobre',N'Novembre',N'Decembre'),
       N'T'+CAST((MONTH(d)-1)/3+1 AS nvarchar(1)), N'S'+CAST((MONTH(d)-1)/6+1 AS nvarchar(1)), FORMAT(d,'yyyy-MM')
FROM j OPTION (MAXRECURSION 0);
GO
INSERT INTO dbo.DIM_Pays VALUES
(N'BHR',N'Bahreïn',N'Moyen-Orient',N'Asie','BHD',N'Arabe'),(N'EGY',N'Egypte',N'Afrique du Nord',N'Afrique','EGP',N'Arabe'),
(N'IRN',N'Iran',N'Moyen-Orient',N'Asie','IRR',N'Persan'),(N'JOR',N'Jordanie',N'Moyen-Orient',N'Asie','JOD',N'Arabe'),
(N'KWT',N'Koweït',N'Moyen-Orient',N'Asie','KWD',N'Arabe'),(N'MYS',N'Malaisie',N'Asie',N'Asie','MYR',N'Malais'),
(N'PAK',N'Pakistan',N'Asie',N'Asie','PKR',N'Ourdou'),(N'QAT',N'Qatar',N'Moyen-Orient',N'Asie','QAR',N'Arabe'),
(N'SAU',N'Arabie Saoudite',N'Moyen-Orient',N'Asie','SAR',N'Arabe'),(N'TUN',N'Tunisie',N'Afrique du Nord',N'Afrique','TND',N'Arabe'),
(N'TUR',N'Turquie',N'Europe/Asie',N'Europe','TRY',N'Turc'),(N'UAE',N'UAE',N'Moyen-Orient',N'Asie','AED',N'Arabe');
INSERT INTO dbo.DIM_Produits_Islamiques VALUES
(N'IJAR',N'Ijara',N'Leasing',N'Leasing',N'Crédit-bail islamique',24,60,7.2),
(N'ISTI',N'Istisna',N'Financement',N'Financement',N'Fabrication sur commande',18,60,9.1),
(N'MUDA',N'Mudaraba',N'Investis.',N'Investissement',N'Capital-investissement',12,48,14.2),
(N'MURA',N'Murabaha',N'Financement',N'Financement',N'Vente à crédit islamique',12,36,8.5),
(N'MUSH',N'Musharaka',N'Partenariat',N'Partenariat',N'Partenariat islamique',6,24,12.5),
(N'QARD',N'Qard Hassan',N'Social',N'Social',N'Prêt sans intérêt',1,12,0),
(N'SALAM',N'Salam',N'Commerce',N'Commerce',N'Vente à terme islamique',3,12,8.8),
(N'SUKU',N'Sukuk',N'Investis.',N'Investissement',N'Obligations islamiques',36,120,6.8),
(N'TAWAR',N'Tawarruq',N'Financement',N'Financement',N'Monétisation islamique',6,24,7.9),
(N'WAKALA',N'Wakala',N'Gestion',N'Gestion',N'Mandat de gestion',1,12,5.5);
GO
