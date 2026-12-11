# Vérifier qu'une optimisation ne change aucun chiffre

Quand on allège un modèle Power BI, qu'on passe à l'actualisation incrémentielle ou qu'on déplace des calculs vers SQL Server, le risque est de changer un chiffre sans s'en rendre compte. Voici la méthode que j'utilise pour le prouver.

## Le principe

On fait une photo de toutes les mesures des rapports avant de toucher au modèle, puis la même photo après, et on compare les deux. Tant qu'il reste un seul écart, la nouvelle version ne part pas en production.

## Étape 1 : la requête DAX

`01_extraction_mesures.dax` sort toutes les mesures utilisées dans les rapports, par année, mois et pays, plus les totaux généraux. Je la lance dans DAX Studio sur le modèle d'origine et j'exporte le résultat en `reference_avant.csv`. Après les changements, je lance exactement la même requête sur le nouveau modèle et j'exporte `resultat_apres.csv`.

Deux détails comptent. Toutes les mesures affichées doivent y être, pas seulement les principales, sinon une régression passe inaperçue. Et le découpage par mois et par pays est important : un total général peut rester juste alors qu'un mois a été mal filtré.

## Étape 2 : la comparaison

```
python 02_comparer.py reference_avant.csv resultat_apres.csv
```

Le script met les deux fichiers au format long (une ligne par mois, pays et mesure) et relève trois types de problèmes : une ligne présente d'un seul côté, une valeur vide d'un seul côté, et un écart de valeur au-delà de la tolérance. Il se termine avec le code 1 au moindre problème, ce qui permet de l'utiliser pour bloquer un déploiement.

## La tolérance

Deux valeurs sont considérées comme identiques si :

```
|avant - après| <= 0,0001 + 0,000000001 × |avant|
```

La partie fixe (0,0001) absorbe les arrondis sur les ratios. La partie relative (un milliardième) absorbe le bruit des calculs en virgule flottante sur les gros montants : additionner des millions de lignes dans un ordre différent peut changer la dernière décimale. Elle reste assez fine pour qu'un écart de 0,01 sur un montant soit signalé, et c'est voulu : une optimisation ne doit changer aucun chiffre visible.

Exemple de sortie quand un montant a bougé :

```
Valeurs comparées       : 6
Lignes d'un seul côté   : 0
Vides d'un seul côté    : 0
Écarts hors tolérance   : 1

Écarts (20 premiers) :
  Pays  Annee  Mois             Mesure   Avant   Apres  Ecart
Koweït   2024     1 Benefice_Net_Total 1234.56 1234.57   0.01

RÉSULTAT : ÉCHEC, les chiffres ont changé.
```
