"""Import automatisé des variables mailles et résultats AHP & Clustering dans PostGIS.
1. Variables métier des mailles (donnees_traitees/mailles/*.csv -> table maille)
2. Résultats AHP & Clustering (donnees_traitees/ahp/*.csv et clustering/*.csv)
3. Calcul de priorite_commune.bati_expose_m2 par jointure spatiale (bati ∩ mailles classe >= 3)
"""
# 3. Import des variables, AHP et clustering (+ bati_expose_m2)
#python .\scripts\07_import_resultats_csv.py

import csv
import getpass
import glob
import io
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

MAILLE_VAR_FILES = [
    (
        ROOT / "donnees_traitees" / "mailles" / "variables_mnt_100m.csv",
        ["pente_moy", "hand_moy", "twi_moy", "flux_max", "depression_moy"],
    ),
    (
        ROOT / "donnees_traitees" / "mailles" / "impermeable_ruissellement_100m.csv",
        ["pct_impermeable", "ruissel_moy"],
    ),
    (
        ROOT / "donnees_traitees" / "mailles" / "densite_bati_100m.csv",
        ["densite_bati"],
    ),
    (
        ROOT / "donnees_traitees" / "mailles" / "densite_routes_casablanca_100m.csv",
        ["densite_routes"],
    ),
    (
        ROOT / "donnees_traitees" / "mailles" / "distance_oued_100m.csv",
        ["distance_oued"],
    ),
    (
        ROOT / "donnees_traitees" / "mailles" / "indice_equip_100m.csv",
        ["indice_equip"],
    ),
    (
        ROOT / "donnees_traitees" / "mailles" / "distance_secours_100m.csv",
        ["distance_secours"],
    ),
]

TABLES = [
    (
        "calcul_ahp",
        ROOT / "donnees_traitees" / "ahp" / "calcul_ahp.csv",
        ["id", "date_calcul", "scenario", "lambda_max", "indice_coherence", "ratio_coherence"],
    ),
    (
        "critere_ahp",
        ROOT / "donnees_traitees" / "ahp" / "critere_ahp.csv",
        ["id", "calcul_id", "variable", "sens", "poids"],
    ),
    (
        "comparaison_paire",
        ROOT / "donnees_traitees" / "ahp" / "comparaison_paire.csv",
        ["calcul_id", "critere_i", "critere_j", "valeur_saaty"],
    ),
    (
        "score_risque",
        ROOT / "donnees_traitees" / "ahp" / "score_risque.csv",
        ["maille_id", "calcul_id", "valeur", "classe"],
    ),
    (
        "modele_clustering",
        ROOT / "donnees_traitees" / "clustering" / "modele_clustering.csv",
        ["id", "calcul_id", "type", "role", "n_clusters", "date_entrainement", "silhouette", "davies_bouldin", "inertie", "covariance", "bic"],
    ),
    (
        "cluster_typologie",
        ROOT / "donnees_traitees" / "clustering" / "cluster_typologie.csv",
        ["id", "modele_id", "libelle", "profil_moyen", "ahp_moyen", "priorite", "intervention"],
    ),
    (
        "affectation_cluster",
        ROOT / "donnees_traitees" / "clustering" / "affectation_cluster.csv",
        ["maille_id", "modele_id", "cluster_id", "probabilite"],
    ),
    (
        "priorite_commune",
        ROOT / "donnees_traitees" / "clustering" / "priorite_commune.csv",
        ["commune_id", "calcul_id", "cluster_dominant_id", "pct_zones_elevees", "score_moyen", "score_max", "bati_expose_m2", "indice_priorite", "rang_priorite", "recommandation"],
    ),
]


def find_psql() -> str:
    """Locate psql executable on PATH or standard Windows PostgreSQL install."""
    found = shutil.which("psql")
    if found:
        return found
    for candidate in sorted(glob.glob(r"C:\Program Files\PostgreSQL\*\bin\psql.exe"), reverse=True):
        return candidate
    raise FileNotFoundError("psql introuvable. Ajoutez PostgreSQL\\bin au PATH.")


def run_psql(psql: str, env: dict, db: str, host: str, port: str, user: str, sql: str, stdin_data: str | None = None) -> str:
    """Execute SQL or COPY FROM STDIN via psql."""
    cmd = [psql, "-h", host, "-p", port, "-U", user, "-d", db, "-v", "ON_ERROR_STOP=1", "-t", "-A", "-c", sql]
    proc = subprocess.run(cmd, env=env, input=stdin_data, text=True, capture_output=True, encoding="utf-8", errors="replace")
    if proc.returncode != 0:
        print(proc.stderr, file=sys.stderr)
        raise RuntimeError(f"Echec psql (code {proc.returncode})")
    return proc.stdout


def build_csv_payload(csv_path: Path, cols: list[str], table: str) -> str:
    """Filter CSV columns and normalize values to match schema_postgis.sql."""
    buf = io.StringIO()
    writer = csv.writer(buf, lineterminator="\n")
    with open(csv_path, encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            if table == "critere_ahp":
                row["sens"] = "+" if row["sens"] == "benefit" else "-"
            writer.writerow([row.get(c, "") for c in cols])
    return buf.getvalue()


def import_maille_variables(psql: str, env: dict, db: str, host: str, port: str, user: str) -> None:
    """Load the 12 raster/OSM variables from donnees_traitees/mailles/*.csv into maille."""
    print("[1/4] Import des 12 variables metier dans maille...")
    for csv_path, cols in MAILLE_VAR_FILES:
        if not csv_path.exists():
            print(f"  [ABSENT] {csv_path}")
            continue
        col_defs = ", ".join(f"{c} DOUBLE PRECISION" for c in cols)
        run_psql(
            psql, env, db, host, port, user,
            sql=f"DROP TABLE IF EXISTS tmp_maille_vars; CREATE UNLOGGED TABLE tmp_maille_vars (id INTEGER PRIMARY KEY, {col_defs});",
        )
        col_list = ", ".join(["id"] + cols)
        copy_sql = f"\\copy tmp_maille_vars ({col_list}) FROM '{csv_path.as_posix()}' WITH (FORMAT csv, HEADER true)"
        run_psql(psql, env, db, host, port, user, sql=copy_sql)

        set_clause = ", ".join(f"{c} = t.{c}" for c in cols)
        run_psql(
            psql, env, db, host, port, user,
            sql=f"UPDATE maille m SET {set_clause} FROM tmp_maille_vars t WHERE m.id = t.id; DROP TABLE tmp_maille_vars;",
        )
        print(f"  [OK] {csv_path.name} -> {', '.join(cols)}")


def main() -> None:
    psql = find_psql()
    host = os.environ.get("PGHOST", "localhost")
    port = os.environ.get("PGPORT", "5432")
    user = os.environ.get("PGUSER", "postgres")
    db = os.environ.get("DB", "geoai_casablanca")

    env = os.environ.copy()
    env["PGCLIENTENCODING"] = "UTF8"
    if not env.get("PGPASSWORD", "").strip():
        env["PGPASSWORD"] = getpass.getpass(f"Mot de passe PostgreSQL de {user} : ")

    import_maille_variables(psql, env, db, host, port, user)

    print("[2/4] Nettoyage idempotent des tables AHP/Clustering...")
    run_psql(psql, env, db, host, port, user, sql="TRUNCATE TABLE calcul_ahp RESTART IDENTITY CASCADE;")

    print("[3/4] Import automatique des 8 CSV AHP & Clustering...")
    for table, csv_path, cols in TABLES:
        if not csv_path.exists():
            print(f"  [ABSENT] {csv_path}")
            continue
        payload = build_csv_payload(csv_path, cols, table)
        col_list = ", ".join(cols)
        copy_sql = f"\\copy {table} ({col_list}) FROM STDIN WITH (FORMAT csv)"
        run_psql(psql, env, db, host, port, user, sql=copy_sql, stdin_data=payload)
        cnt = run_psql(psql, env, db, host, port, user, sql=f"SELECT COUNT(*) FROM {table};").strip()
        print(f"  [OK] {table:<20} -> {cnt} lignes")

    print("[4/4] Calcul de priorite_commune.bati_expose_m2 + sequences + ANALYZE...")
    bati_sql = """
    UPDATE priorite_commune pc
    SET bati_expose_m2 = COALESCE(sub.bati_m2, 0)
    FROM (
        SELECT
            m.commune_id,
            s.calcul_id,
            ROUND(SUM(ST_Area(ST_Intersection(b.geom, m.geom)))::NUMERIC, 2) AS bati_m2
        FROM maille m
        JOIN score_risque s ON s.maille_id = m.id
        JOIN bati b         ON ST_Intersects(b.geom, m.geom)
        WHERE s.classe >= 3
          AND m.commune_id IS NOT NULL
        GROUP BY m.commune_id, s.calcul_id
    ) sub
    WHERE pc.commune_id = sub.commune_id
      AND pc.calcul_id  = sub.calcul_id;
    UPDATE priorite_commune SET bati_expose_m2 = 0 WHERE bati_expose_m2 IS NULL;
    """
    run_psql(psql, env, db, host, port, user, sql=bati_sql)

    seq_sql = (
        "SELECT setval(pg_get_serial_sequence('calcul_ahp','id'), COALESCE((SELECT MAX(id) FROM calcul_ahp),1)); "
        "SELECT setval(pg_get_serial_sequence('critere_ahp','id'), COALESCE((SELECT MAX(id) FROM critere_ahp),1)); "
        "SELECT setval(pg_get_serial_sequence('modele_clustering','id'), COALESCE((SELECT MAX(id) FROM modele_clustering),1)); "
        "SELECT setval(pg_get_serial_sequence('cluster_typologie','id'), COALESCE((SELECT MAX(id) FROM cluster_typologie),1)); "
        "ANALYZE maille; ANALYZE score_risque; ANALYZE affectation_cluster; ANALYZE priorite_commune;"
    )
    run_psql(psql, env, db, host, port, user, sql=seq_sql)
    print("Termine ! Toutes les colonnes de maille, priorite_commune et les vues sont peuplees.")


if __name__ == "__main__":
    main()
