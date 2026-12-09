"""Question 4 — Recommandations priorisées pour les décideurs.

Étapes (aucune manipulation manuelle) :
1. Exécute scripts/06_recommandations.sql : calcule les 5 recommandations et leurs
   couches (reco_zone, reco_point, reco_ligne) dans la base PostGIS.
2. Exporte les couches en GeoJSON EPSG:4326 pour la webmap MapLibre, et la liste
   des recommandations en JSON pour le panneau latéral.
3. Génère la note Livrable_phase6/note_recommandations.md à partir de la base.

Prérequis : Q2 (06_enrichissement_Q2.py) et Q1 (06_generalisation_agregation.sql)
déjà exécutés sur la même base.

Usage :
    python .\\scripts\\06_recommandations.py
    python .\\scripts\\06_recommandations.py --sans-sql   # export + note seulement

Variables d'environnement (optionnelles) : PGHOST, PGPORT, PGUSER, PGPASSWORD, DB.
Bibliothèque standard uniquement (pas de dépendance Python à installer).
"""

import argparse
import getpass
import glob
import json
import os
import shutil
import subprocess
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SQL_RECO = ROOT / "scripts" / "06_recommandations.sql"
DOSSIER_EXPORT = ROOT / "donnees_traitees" / "recommandations"
NOTE = ROOT / "Livrable_phase6" / "note_recommandations.md"

COUCHES = {
    "reco_zones.geojson": "pub_reco_zone",
    "reco_points.geojson": "pub_reco_point",
    "reco_lignes.geojson": "pub_reco_ligne",
}


# ---------------------------------------------------------------------------
# Accès PostgreSQL (même logique que 06_enrichissement_Q2.py)
# ---------------------------------------------------------------------------
def find_psql() -> str:
    found = shutil.which("psql")
    if found:
        return found
    for candidate in sorted(glob.glob(r"C:\Program Files\PostgreSQL\*\bin\psql.exe"), reverse=True):
        return candidate
    raise FileNotFoundError("psql introuvable. Ajoutez PostgreSQL\\bin au PATH.")


class Base:
    def __init__(self) -> None:
        self.psql = find_psql()
        self.host = os.environ.get("PGHOST", "localhost")
        self.port = os.environ.get("PGPORT", "5432")
        self.user = os.environ.get("PGUSER", "postgres")
        self.db = os.environ.get("DB", "geoai_casablanca")
        self.env = os.environ.copy()
        self.env["PGCLIENTENCODING"] = "UTF8"
        if not self.env.get("PGPASSWORD", "").strip():
            self.env["PGPASSWORD"] = getpass.getpass(f"Mot de passe PostgreSQL de {self.user} : ")

    def _run(self, args: list[str]) -> str:
        cmd = [self.psql, "-h", self.host, "-p", self.port, "-U", self.user,
               "-d", self.db, "-v", "ON_ERROR_STOP=1", *args]
        proc = subprocess.run(cmd, env=self.env, capture_output=True,
                              text=True, encoding="utf-8", errors="replace")
        if proc.returncode != 0:
            print(proc.stderr, file=sys.stderr)
            raise RuntimeError(f"Echec psql (code {proc.returncode})")
        return proc.stdout

    def fichier(self, chemin: Path) -> str:
        return self._run(["-f", str(chemin)])

    def json(self, sql: str):
        """Exécute une requête qui renvoie une seule valeur JSON."""
        out = self._run(["-t", "-A", "-q", "-c", sql]).strip()
        return json.loads(out) if out else None


def lignes(base: Base, sql: str) -> list[dict]:
    return base.json(f"SELECT COALESCE(json_agg(t), '[]'::json) FROM ({sql}) t")


# ---------------------------------------------------------------------------
# Exports pour la webmap
# ---------------------------------------------------------------------------
def exporter_geojson(base: Base) -> dict[str, int]:
    DOSSIER_EXPORT.mkdir(parents=True, exist_ok=True)
    comptes = {}
    for nom_fichier, vue in COUCHES.items():
        fc = base.json(f"""
            SELECT json_build_object(
                'type', 'FeatureCollection',
                'name', '{vue}',
                'features', COALESCE(json_agg(json_build_object(
                    'type', 'Feature',
                    'id', v.id,
                    'geometry', ST_AsGeoJSON(ST_Transform(v.geom, 4326), 6)::json,
                    'properties', to_jsonb(v) - 'geom'
                ) ORDER BY v.rang, v.rang_local), '[]'::json))
            FROM {vue} v""")
        # « detail » est du texte dans les vues (compatible GeoServer) : on le
        # redonne sous forme d'objet pour la webmap
        for f in fc["features"]:
            d = f["properties"].get("detail")
            if isinstance(d, str):
                f["properties"]["detail"] = json.loads(d)
        (DOSSIER_EXPORT / nom_fichier).write_text(
            json.dumps(fc, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        comptes[nom_fichier] = len(fc["features"])

    recos = lignes(base, """
        SELECT rang, code, titre, utilisateurs_cibles, action, justification, indicateur,
               valeur_indicateur, unite, seuil_declenchement, horizon, couche, limites
        FROM recommandation ORDER BY rang""")
    (DOSSIER_EXPORT / "recommandations.json").write_text(
        json.dumps(recos, ensure_ascii=False, indent=2), encoding="utf-8")
    comptes["recommandations.json"] = len(recos)
    return comptes


# ---------------------------------------------------------------------------
# Note de recommandations (Markdown)
# ---------------------------------------------------------------------------
def nb(x, dec=0) -> str:
    if x is None:
        return "—"
    s = f"{float(x):,.{dec}f}"
    return s.replace(",", "\u202f").replace(".", ",")


def tableau(entetes: list[str], rangees: list[list]) -> str:
    out = ["| " + " | ".join(entetes) + " |", "|" + "---|" * len(entetes)]
    out += ["| " + " | ".join(str(c) for c in r) + " |" for r in rangees]
    return "\n".join(out)


def generer_note(base: Base) -> None:
    p = lignes(base, "SELECT * FROM param_recommandation")[0]
    st = lignes(base, "SELECT * FROM reco_stats")[0]
    meta = lignes(base, """
        SELECT m.id, m.type, m.n_clusters, m.date_entrainement, a.scenario, a.date_calcul
        FROM modele_clustering m JOIN calcul_ahp a ON a.id = m.calcul_id
        WHERE m.id = (SELECT modele_id FROM param_recommandation)""")[0]
    recos = lignes(base, "SELECT * FROM recommandation ORDER BY rang")

    details = {
        "R1": ("Poches retenues (classées par bâti exposé)",
               ["Rang", "Poche", "Surface (ha)", "Bâti exposé (m²)", "Score AHP moyen", "Distance au secours (km)"],
               lignes(base, """SELECT rang_local, libelle, surface_ha, bati_expose_m2, score_moyen, distance_secours_m
                               FROM pub_reco_zone WHERE code = 'R1' ORDER BY rang_local LIMIT 10"""),
               lambda r: [r["rang_local"], r["libelle"], nb(r["surface_ha"]), nb(r["bati_expose_m2"]),
                          nb(r["score_moyen"], 3), nb(r["distance_secours_m"] / 1000, 1)]),
        "R2": ("Établissements à traiter en premier",
               ["Rang", "Établissement", "Type OSM", "Commune", "Score AHP", "Distance au secours (km)"],
               lignes(base, """SELECT rang_local, nom, fclass, commune, score_ahp, distance_secours_m
                               FROM pub_reco_point WHERE code = 'R2' ORDER BY rang_local LIMIT 15"""),
               lambda r: [r["rang_local"], r["nom"], r["fclass"], r["commune"], nb(r["score_ahp"], 3),
                          nb(r["distance_secours_m"] / 1000, 1)]),
        "R3": ("Communes très prioritaires",
               ["Rang", "Commune", "Zones P1–P2 (%)", "Risque élevé (ha)", "Bâti exposé (m²)",
                "Habitants estimés", "Intervention type"],
               lignes(base, """SELECT rang_local, libelle, surface_ha, bati_expose_m2, population_est,
                                      detail::jsonb AS d
                               FROM pub_reco_zone WHERE code = 'R3' ORDER BY rang_local"""),
               lambda r: [r["rang_local"], r["libelle"], nb(r["d"]["pct_zones_elevees"], 1), nb(r["surface_ha"]),
                          nb(r["bati_expose_m2"]), nb(r["population_est"]), r["d"].get("intervention") or "—"]),
        "R4": ("Tronçons les plus exposés",
               ["Rang", "Voie", "Type", "Commune", "Longueur exposée (m)", "Score AHP moyen"],
               lignes(base, """SELECT rang_local, nom_rue, type_voie, commune, longueur_exposee_m, score_moyen
                               FROM pub_reco_ligne WHERE code = 'R4' ORDER BY rang_local LIMIT 15"""),
               lambda r: [r["rang_local"], r["nom_rue"] or "(sans nom)", r["type_voie"], r["commune"],
                          nb(r["longueur_exposee_m"]), nb(r["score_moyen"], 3)]),
        "R5": ("Zones les plus étendues",
               ["Rang", "Zone", "Surface (ha)", "Score AHP moyen"],
               lignes(base, """SELECT rang_local, libelle, surface_ha, score_moyen
                               FROM pub_reco_zone WHERE code = 'R5' ORDER BY rang_local LIMIT 10"""),
               lambda r: [r["rang_local"], r["libelle"], nb(r["surface_ha"]), nb(r["score_moyen"], 3)]),
    }

    md = []
    md.append("# Note de recommandations — Risque d'inondation, région Casablanca-Settat\n")
    md.append(f"*Note générée automatiquement par `scripts/06_recommandations.py` le "
              f"{datetime.now():%d/%m/%Y à %H:%M}. Ne pas la modifier à la main : relancer le script.*\n")
    md.append("**Phase 6 — Question 4.** Base `geoai_casablanca`, CRS EPSG:26191. "
              f"Modèle : {meta['type']} (id {meta['id']}, k = {meta['n_clusters']}, entraîné le "
              f"{meta['date_entrainement'][:10]}), scénario AHP « {meta['scenario']} » "
              f"(calcul du {meta['date_calcul'][:10]}).\n")

    md.append("## 1. Synthèse\n")
    md.append(tableau(
        ["Rang", "Recommandation", "Pour qui", "Indicateur", "Horizon"],
        [[r["rang"], f"**{r['code']}** — {r['titre']}", r["utilisateurs_cibles"],
          f"{nb(r['valeur_indicateur'], 1 if r['unite'] == 'km' else 0)} {r['unite']}", r["horizon"]]
         for r in recos]))
    md.append("")

    md.append("## 2. Méthode commune\n")
    md.append(
        f"Une maille de 100 m est dite **à risque élevé** quand deux résultats concordent : sa classe AHP est "
        f"au moins {p['classe_ahp_min']} (sur 5) **et** son cluster GMM est de priorité {p['priorite_gmm_max']} ou moins. "
        f"Exiger l'accord des deux évite de s'appuyer sur un seul modèle. "
        f"Cela représente {nb(st['nb_mailles_risque'])} mailles sur {nb(st['nb_mailles_total'])} "
        f"({nb(100 * st['nb_mailles_risque'] / st['nb_mailles_total'], 1)} %), dont "
        f"{nb(st['nb_mailles_bati_risque'])} contiennent du bâti OSM.\n")
    md.append(
        "**Règle de priorisation des recommandations :** (1) la sécurité des personnes passe avant celle des biens, "
        "(2) l'action la plus urgente passe avant l'action de long terme, (3) à niveau égal, l'enjeu mesuré le plus "
        "important passe en premier. À l'intérieur de chaque recommandation, les éléments sont classés "
        "(`rang_local`) : poches par bâti exposé, établissements par type puis score, communes par indice de "
        "priorité, tronçons par longueur exposée pondérée par le type de voie (autoroute ×4, voie express ×3, "
        "primaire ×2, secondaire ×1), zones par surface.\n")
    md.append("Paramètres utilisés (table `param_recommandation`, modifiables puis rejouables) :\n")
    md.append(tableau(["Paramètre", "Valeur", "Rôle"], [
        ["`classe_ahp_min`", p["classe_ahp_min"], "Classe AHP minimale d'une maille à risque élevé"],
        ["`priorite_gmm_max`", p["priorite_gmm_max"], "Priorité GMM maximale d'une maille à risque élevé"],
        ["`seuil_secours_m`", nb(p["seuil_secours_m"]), "Distance au secours au-delà de laquelle une zone est mal desservie (R1, R2)"],
        ["`dbscan_eps_m` / `dbscan_min_mailles`", f"{nb(p['dbscan_eps_m'])} / {p['dbscan_min_mailles']}", "Regroupement des mailles bâties en poches (R1)"],
        ["`r4_longueur_min_m`", nb(p["r4_longueur_min_m"]), "Longueur exposée minimale d'un tronçon (R4)"],
        ["`r5_distance_bati_m` / `r5_surface_min_ha`", f"{nb(p['r5_distance_bati_m'])} / {nb(p['r5_surface_min_ha'])}", "Définition du front d'urbanisation (R5)"],
    ]))
    md.append("")

    md.append("## 3. Recommandations détaillées\n")
    for r in recos:
        titre_tab, entetes, rangees, fmt = details[r["code"]]
        md.append(f"### {r['code']} — {r['titre']}\n")
        md.append(f"**Priorité {r['rang']} · {r['horizon']} · pour : {r['utilisateurs_cibles']}**\n")
        md.append(f"**Action.** {r['action']}\n")
        md.append(f"**Justification par les données.** {r['justification']}\n")
        md.append(f"**Seuil de déclenchement.** {r['seuil_declenchement']}.\n")
        md.append(f"**{titre_tab}** (extrait ; liste complète dans la couche `{r['couche']}` de la webmap) :\n")
        md.append(tableau(entetes, [fmt(x) for x in rangees]))
        md.append("")
        md.append(f"**Limites.** {r['limites']}\n")

    md.append("## 4. Limites communes\n")
    md.append(
        "- Les priorités reflètent surtout l'**aléa** : dans l'AHP, l'aléa pèse environ 83 % et la vulnérabilité 17 % (phase 4).\n"
        "- La référence AHP n'est pas indépendante des features du clustering, et aucune validation sur des "
        "inondations observées (points noirs) n'a encore été faite : les recommandations désignent des zones "
        "**à vérifier en priorité**, pas des zones dont l'inondation est prouvée.\n"
        f"- Le bâti OSM est très incomplet ({nb(st['bati_total_m2'] / 1e6, 1)} km² cartographiés pour toute la région) : "
        "les surfaces de bâti exposé sont des minimums.\n"
        "- Les distances aux secours (Q2) sont des distances à vol d'oiseau vers 50 points OSM ; elles surestiment "
        "l'isolement là où des unités existent sans être cartographiées.\n")

    md.append("## 5. Intégration et reproductibilité\n")
    md.append(
        "- Tables : `recommandation` (5 lignes), `reco_zone`, `reco_point`, `reco_ligne` (clé étrangère vers "
        "`recommandation`, EPSG:26191, index GiST).\n"
        "- Vues de diffusion pour GeoServer / pg_featureserv : `pub_reco_zone`, `pub_reco_point`, `pub_reco_ligne`.\n"
        "- Fichiers pour la webmap (EPSG:4326) : `donnees_traitees/recommandations/` "
        "(`reco_zones.geojson`, `reco_points.geojson`, `reco_lignes.geojson`, `recommandations.json`), "
        "affichés par `webmap/recommandations.js` (couches + panneau).\n"
        "- Rejeu : `python scripts/06_recommandations.py` (recalcule tout et régénère cette note).\n")

    NOTE.parent.mkdir(parents=True, exist_ok=True)
    NOTE.write_text("\n".join(md), encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sans-sql", action="store_true",
                        help="ne pas recalculer les tables (export et note seulement)")
    args = parser.parse_args()

    base = Base()
    if not args.sans_sql:
        print("[1/3] Calcul des recommandations (06_recommandations.sql)...")
        print(base.fichier(SQL_RECO))
    else:
        print("[1/3] Calcul ignoré (--sans-sql)")

    print("[2/3] Export pour la webmap (EPSG:4326)...")
    for fichier, n in exporter_geojson(base).items():
        print(f"      {DOSSIER_EXPORT.relative_to(ROOT) / fichier} : {n} entités")

    print("[3/3] Génération de la note de recommandations...")
    generer_note(base)
    print(f"      {NOTE.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
