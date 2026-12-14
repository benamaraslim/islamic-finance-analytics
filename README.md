# Islamic Finance Analytics

Ce projet est un tableau de bord Power BI qui compare 30 institutions de finance islamique (banques, fonds et takaful) réparties dans 12 pays, de janvier 2020 à novembre 2026. J'ai monté toute la chaîne moi-même : les fichiers sources, l'entrepôt SQL Server, le chargement avec SSIS, puis le modèle et le rapport dans Power BI.

Un point important avant tout : c'est la reconstitution d'une mission réelle, faite sur des données simulées. Les noms des institutions sont inventés (Banque Alpha, Fonds Beta, Takaful Gamma…), et il n'y a aucune donnée client dans ce dépôt.

## Le besoin

Le client voulait pouvoir comparer ses institutions membres d'un pays à l'autre : leur rentabilité (ROA, ROE), leur solidité (ratio d'adéquation du capital), la qualité de leurs financements (NPF), leur liquidité, et l'activité de leurs produits, comme les sukuk, la mourabaha ou l'ijara.

## Comment c'est construit

Les données arrivent sous forme de trois fichiers CSV et d'un fichier Excel, dans le dossier `data/`. Quatre packages SSIS les chargent dans une base SQL Server, `IFA_DWH` : un package pour les institutions, un pour les indicateurs financiers mensuels, un pour les produits et un pour les taux de change. Power BI lit ensuite cette base.

```mermaid
flowchart LR
    A[CSV et Excel] -->|4 packages SSIS| B[(SQL Server IFA_DWH)]
    B --> C[Vue de dédoublonnage]
    B --> D[Modèle Power BI]
    C --> D
    D --> E[Rapport de 5 pages]
```

Le modèle est un schéma en étoile classique. Au centre, trois tables de faits : les indicateurs financiers (une déclaration mensuelle par institution), les émissions de produits islamiques, et les taux de change de 12 devises vers le dollar. Autour, les dimensions : institutions, pays, produits et calendrier. J'ai regroupé toutes les mesures dans une table à part pour que le modèle reste lisible.

```mermaid
erDiagram
    DIM_Institutions ||--o{ FACT_Indicateurs_Financiers : ID_Institution
    DIM_Institutions ||--o{ FACT_Produits_Islamiques : ID_Institution
    DIM_Calendrier ||--o{ FACT_Indicateurs_Financiers : Date_Val
    DIM_Calendrier ||--o{ FACT_Produits_Islamiques : Date_Emission
    DIM_Produits_Islamiques ||--o{ FACT_Produits_Islamiques : Code_Type
```

Deux tables ne sont pas encore reliées au reste du modèle : `DIM_Pays`, car le pays est déjà porté par `DIM_Institutions`, et `FACT_Taux_Change`, qui sert de référence pour les conversions. Les relier proprement fait partie des améliorations prévues.

![Modèle de données](docs/modele.png)

## Le rapport

Le rapport a cinq pages. Les données s'arrêtent à novembre 2026 : l'année 2026 n'a donc que onze mois, ce qui explique la baisse de certains totaux annuels sur les graphiques. La première donne une vue d'ensemble : actifs, bénéfices, nombre d'institutions et de pays. La deuxième compare les institutions entre elles sur la rentabilité et les coûts. La troisième porte sur les produits islamiques, leurs volumes et leurs taux de profit. La quatrième montre la répartition géographique, et la dernière suit la conformité : capital, financements non performants, liquidité et notation charia.

![Vue globale](docs/screenshots/01_vue_globale.png)
![Performance des institutions](docs/screenshots/02_performance.png)
![Produits islamiques](docs/screenshots/03_produits.png)
![Analyse géographique](docs/screenshots/04_geographie.png)
![Indicateurs et conformité](docs/screenshots/05_conformite.png)

## Ce que j'ai découvert en reprenant le projet

En préparant ce dépôt, j'ai relu mon propre travail avec un œil critique et j'ai lancé quelques contrôles sur les données (`sql/03_controles_qualite.sql`). J'ai trouvé quatre problèmes que je n'avais pas vus la première fois, et trois d'entre eux faussaient des chiffres du rapport.

Le plus gros concerne les doublons. Je pensais avoir une déclaration par institution et par mois, mais les 6 917 lignes ne couvrent en réalité que 2 322 couples institution-mois : certaines institutions ont jusqu'à onze déclarations pour le même mois. Résultat, en additionnant le bénéfice, j'obtenais 181 972 M$ pour 2024, alors qu'avec une seule déclaration par mois on tombe à 62 744 M$. J'ai ajouté une vue SQL qui ne garde que la dernière déclaration reçue (`sql/04_vue_indicateurs_dedoublonnes.sql`), et la même règle dans le modèle Power BI avec la colonne calculée `Retenue`. Le script de la vue contient aussi la requête qui donne ces chiffres. Chez un vrai client, je ferais valider cette règle par le métier avant de l'appliquer.

Le deuxième problème vient de ma façon de calculer les ratios. Dans la première version, j'affichais la moyenne des ROA fournis par la source. Le souci, c'est qu'une petite institution pèse alors autant qu'une grande. Sur 2024, la moyenne simple donnait un ROA mensuel de 0,32 %, alors que le vrai ratio, bénéfice total sur actifs totaux, est de 0,43 %. Dans la nouvelle version, je recalcule le ROA à partir des montants : le rapport affiche le ROA mensuel pondéré, c'est-à-dire la somme des bénéfices sur la somme des actifs des mois de la période. Pour le ROE, le CAR et le NPF, la source ne fournit pas les montants nécessaires, donc je les pondère au moins par la taille des institutions.

Le troisième problème se voyait pourtant en première page : la carte « Total Actifs » de la première version affichait 188,18 M en millions de dollars, soit 188 000 milliards de dollars, sur les données de 2020 à 2024. La mesure additionnait les actifs de tous les mois et de toutes les déclarations, alors qu'un actif est un stock : on prend sa valeur à la fin de la période, on ne l'additionne pas dans le temps. La mesure v2 `Total_Actifs_USD_M` prend le dernier mois déclaré de la période : fin novembre 2026, le total est de 1 529 581 M$, soit environ 1 530 milliards de dollars. Ce mois-là, deux institutions n'ont pas déclaré (une aux Émirats et la seule institution du Pakistan). Elles ne sont pas comptées, et la mesure `Nb_Sans_Declaration_Fin_Periode` permet de l'afficher à côté du total. Une première écriture avec `LASTDATE` ne marchait pas : le calendrier est au jour et les faits sont datés du 1er du mois, donc le dernier jour d'un mois ou d'une année n'a aucune ligne et la mesure renvoyait vide.

Le dernier problème est plus discret : mes fichiers CSV sont en UTF-8, mais SSIS les lisait en Windows-1252. Les accents pouvaient donc s'abîmer, et « Koweït » devenir « KoweÃ¯t ». J'ai corrigé la page de codes dans les packages.

Voici les principales mesures de la nouvelle version :

```dax
Date_Fin_Periode =
CALCULATE (
    MAX ( FACT_Indicateurs_Financiers[Date_Val] ),
    FACT_Indicateurs_Financiers[Retenue] = 1,
    REMOVEFILTERS ( DIM_Institutions )
)

Total_Actifs_USD_M =
VAR vFin = [Date_Fin_Periode]
RETURN
    CALCULATE (
        SUM ( FACT_Indicateurs_Financiers[Total_Actifs_USD_M] ),
        FACT_Indicateurs_Financiers[Retenue] = 1,
        DIM_Calendrier[Date_Val] = vFin
    )

ROA_Moyen =
DIVIDE (
    CALCULATE ( SUM ( FACT_Indicateurs_Financiers[Benefice_Net_USD_M] ), FACT_Indicateurs_Financiers[Retenue] = 1 ),
    CALCULATE ( SUM ( FACT_Indicateurs_Financiers[Total_Actifs_USD_M] ), FACT_Indicateurs_Financiers[Retenue] = 1 )
) * 100
```

Les autres, avec la colonne `Retenue`, sont dans `powerbi/mesures_v2.dax`. Ce sont les mesures du rapport, relues dans Power BI et testées sur la base.

## Pour faire tourner le projet

Copiez le dossier `data` dans `C:\IFA\data\`, puis créez la base avec `sql/01_creation_base.sql` : le script crée les tables et remplit le calendrier, les pays et les produits. Ouvrez ensuite `IFA_ETL.slnx` dans Visual Studio (avec l'extension SSIS), lancez les quatre packages, puis exécutez les deux autres scripts du dossier `sql/`. Le fichier Power BI n'est pas publié ici, car il garde une copie des données en cache : les captures du rapport sont dans `docs/screenshots/`, toutes les mesures dans `powerbi/mesures_v2.dax` et le thème dans `powerbi/IFA_Theme.json`.

## Trois exemples complémentaires

Le dossier `exemples/` regroupe trois sujets dont j'ai parlé dans mes échanges, chacun avec son propre README et des données synthétiques :

- `01_verification_dax` : comment je prouve qu'une optimisation du modèle ne change aucun chiffre, avec une requête DAX par mois et un script de comparaison qui bloque au moindre écart ;
- `02_correction_dimensions` : le cas des dimensions vides, reproduit sur une base de démonstration, corrigé, puis protégé par un contrôle qui arrête le chargement ;
- `03_actualisation_incrementale` : l'actualisation incrémentielle sur une table de 2 millions de lignes, la vérification du repli des requêtes, et le traitement des lignes en retard et des suppressions.

Les scripts SQL des exemples 2 et 3 ont été exécutés sur SQL Server 2025 avant d'être publiés.

## Ce que j'améliorerais ensuite

Aujourd'hui, les packages rechargent les fichiers en entier à chaque fois, sur des tables vides recréées par le script de création. Pour ces volumes ça suffit largement, mais avec plus de données je passerais à un chargement incrémental. J'ajouterais aussi une table pour récupérer les lignes en erreur au lieu de bloquer tout le chargement, et un journal du nombre de lignes chargées. Enfin, le rapport n'a pas encore de sécurité au niveau des lignes : la suite logique serait que chaque institution ne voie que ses propres chiffres, avec des moyennes par pays pour se situer.

---

Slim Ben Amara · [Portfolio](https://slim-benamara.netlify.app) · [LinkedIn](https://linkedin.com/in/slim-ben-amara)
