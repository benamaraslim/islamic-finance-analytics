// ============================================================
// Actualisation incrémentielle Power BI
// Étape 2 : la requête Power Query de la table de faits.
//
// Prérequis dans Power BI Desktop (Accueil > Transformer les données) :
//   Gérer les paramètres > Nouveau
//     RangeStart : type Date/Heure, valeur 01/01/2023 00:00:00
//     RangeEnd   : type Date/Heure, valeur 01/02/2023 00:00:00
//   Les noms RangeStart et RangeEnd sont imposés par Power BI.
//   En Desktop, seule la période entre les deux est chargée : le fichier reste léger.
// ============================================================

let
    Source = Sql.Database("localhost", "IFA_DWH"),
    Transactions = Source{[Schema = "dbo", Item = "VW_Transactions_PowerBI"]}[Data],

    // Le filtre de partition. Deux règles :
    //   - borne de début incluse (>=) et borne de fin exclue (<),
    //     sinon une ligne tombant pile sur la limite serait chargée dans deux partitions ;
    //   - la colonne est de type Date/Heure, comme les paramètres : pas de conversion
    //     de colonne, qui empêcherait le repli vers SQL Server.
    Filtre_Partition = Table.SelectRows(
        Transactions,
        each [Date_Transaction] >= RangeStart and [Date_Transaction] < RangeEnd
    ),

    // Étapes qui se replient elles aussi : choix de colonnes, typage simple.
    Colonnes = Table.SelectColumns(
        Filtre_Partition,
        {"ID_Transaction", "Date_Transaction", "ID_Agence", "ID_Produit",
         "Montant_USD", "Commission_USD", "Date_Maj"}
    ),
    Types = Table.TransformColumnTypes(
        Colonnes,
        {{"Montant_USD", type number}, {"Commission_USD", type number}}
    )
in
    Types

// ------------------------------------------------------------
// Si la colonne de date est de type Date (et non Date/Heure) dans SQL Server,
// convertir les paramètres et non la colonne :
//   each [Date_Transaction] >= Date.From(RangeStart)
//    and [Date_Transaction] <  Date.From(RangeEnd)
//
// Si la date est stockée en entier AAAAMMJJ (clé de date d'entrepôt),
// passer par une fonction qui convertit les paramètres en entier :
//   DateEnCle = (d as datetime) as number =>
//       Date.Year(d) * 10000 + Date.Month(d) * 100 + Date.Day(d)
//   each [ID_Date] >= DateEnCle(RangeStart) and [ID_Date] < DateEnCle(RangeEnd)
// ------------------------------------------------------------

// ------------------------------------------------------------
// Politique d'actualisation (clic droit sur la table > Actualisation incrémentielle) :
//   Archiver les données commençant : 3 ans avant la date d'actualisation
//   Actualiser de façon incrémentielle les données : 3 mois avant la date d'actualisation
//   Détecter les modifications de données : colonne Date_Maj
//   Actualiser uniquement les périodes complètes : non (les transactions du jour comptent)
//
// - La fenêtre de 3 mois couvre les lignes en retard habituelles.
// - « Détecter les modifications » évite de recharger, dans ces 3 mois,
//   les mois où rien n'a changé depuis la dernière actualisation.
// - Les retards plus anciens que 3 mois, et toutes les suppressions, passent par une
//   actualisation ciblée de la partition (voir 04_rafraichir_partition.json).
// ------------------------------------------------------------
