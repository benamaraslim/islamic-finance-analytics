"""
Vérification avant / après une optimisation du modèle
Étape 2 : comparer les deux exports de la requête DAX.

Utilisation :
    python 02_comparer.py reference_avant.csv resultat_apres.csv

Le script s'arrête avec le code 1 s'il trouve le moindre écart :
on peut donc l'appeler dans une chaîne de déploiement et bloquer
la mise en production.

Règle de tolérance :
    une valeur est identique si |avant - après| <= ABS_TOL + REL_TOL * |avant|
    - ABS_TOL = 0,0001 : absorbe les arrondis sur les ratios (0,4977 % ...).
    - REL_TOL = 1e-9   : absorbe le bruit des nombres à virgule flottante
                         sur les gros montants (somme de millions d'USD),
                         sans masquer une vraie différence.
Un écart de 0,01 sur un montant en millions est donc signalé :
c'est voulu, une optimisation ne doit changer aucun chiffre.
"""

import sys

import pandas as pd

ABS_TOL = 1e-4
REL_TOL = 1e-9


def charger(chemin: str) -> pd.DataFrame:
    df = pd.read_csv(chemin, sep=None, engine="python")
    # DAX Studio écrit les en-têtes sous la forme Table[Colonne] ou [Mesure]
    df.columns = [c.split("[")[-1].rstrip("]") for c in df.columns]
    return df


def main(avant_csv: str, apres_csv: str) -> int:
    avant = charger(avant_csv)
    apres = charger(apres_csv)

    if list(avant.columns) != list(apres.columns):
        print("Les colonnes ne sont pas les mêmes :")
        print("  avant :", list(avant.columns))
        print("  après :", list(apres.columns))
        return 1

    cles = [c for c in avant.columns if not pd.api.types.is_numeric_dtype(avant[c])]
    cles += [c for c in ("Annee", "Mois") if c in avant.columns and c not in cles]
    mesures = [c for c in avant.columns if c not in cles]

    # Format long : une ligne par clé et par mesure
    a = avant.melt(id_vars=cles, value_vars=mesures, var_name="Mesure", value_name="Avant")
    b = apres.melt(id_vars=cles, value_vars=mesures, var_name="Mesure", value_name="Apres")
    m = a.merge(b, on=cles + ["Mesure"], how="outer", indicator=True)

    # 1. Lignes présentes d'un seul côté (un mois ou un pays disparu, par exemple)
    manquantes = m[m["_merge"] != "both"]

    # 2. Valeurs vides d'un seul côté
    communes = m[m["_merge"] == "both"].copy()
    vide_a = communes["Avant"].isna()
    vide_b = communes["Apres"].isna()
    vides = communes[vide_a != vide_b]

    # 3. Valeurs différentes au-delà de la tolérance
    remplies = communes[~vide_a & ~vide_b].copy()
    remplies["Ecart"] = (remplies["Avant"] - remplies["Apres"]).abs()
    seuil = ABS_TOL + REL_TOL * remplies["Avant"].abs()
    ecarts = remplies[remplies["Ecart"] > seuil]

    print(f"Valeurs comparées       : {len(communes)}")
    print(f"Lignes d'un seul côté   : {len(manquantes)}")
    print(f"Vides d'un seul côté    : {len(vides)}")
    print(f"Écarts hors tolérance   : {len(ecarts)}")

    if len(manquantes) or len(vides) or len(ecarts):
        for titre, d in (("Lignes d'un seul côté", manquantes),
                         ("Vides d'un seul côté", vides),
                         ("Écarts", ecarts.sort_values("Ecart", ascending=False))):
            if len(d):
                print(f"\n{titre} (20 premiers) :")
                print(d.drop(columns="_merge").head(20).to_string(index=False))
        print("\nRÉSULTAT : ÉCHEC, les chiffres ont changé.")
        return 1

    print("\nRÉSULTAT : OK, aucun chiffre n'a changé.")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1], sys.argv[2]))
