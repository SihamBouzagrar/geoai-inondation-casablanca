"""Automatisation complète de la Question 2 :
1. Lecture dynamique du fichier brut HCP RGPH 2024 (donnees_brutes/hcp/*.xlsx)
2. Appariement administratif avec la table `commune` (code_commune, densite_hab_km2)
3. Exécution des jointures spatiales (commune + zone_secours sur `maille`)
4. Contrôle qualité final
  """          
# 2. Enrichissement Q2 : HCP, commune_id, zone_secours, v_maille_risque
# python .\scripts\07_enrichissement_Q2.py


import difflib
import getpass
import glob
import os
import re
import shutil
import subprocess
import sys
import unicodedata
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SQL_SPATIAL = ROOT / "scripts" / "07_jointures_spatiales.sql"


def find_psql() -> str:
    """Locate psql executable on PATH or standard Windows PostgreSQL install."""
    found = shutil.which("psql")
    if found:
        return found
    for candidate in sorted(glob.glob(r"C:\Program Files\PostgreSQL\*\bin\psql.exe"), reverse=True):
        return candidate
    raise FileNotFoundError("psql introuvable. Ajoutez PostgreSQL\\bin au PATH.")


def norm_latin(text: str) -> str:
    """Normalize French/Latin commune names for matching."""
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii").lower()
    for prefix in (
        "commune de ",
        "commune d'",
        "arrondissement de ",
        "arrondissement d'",
        "municipalite de ",
        "pachalik de ",
        "commune ",
    ):
        text = text.replace(prefix, "")
    return re.sub(r"[^a-z0-9]+", " ", text).strip()


def norm_arabic(text: str) -> str:
    """Extract and normalize Arabic commune names for matching."""
    ar = "".join(re.findall(r"[\u0600-\u06FF\s]+", text))
    for prefix in ("جماعة ", "مقاطعة ", "باشوية ", "بلدية "):
        ar = ar.replace(prefix, "")
    return re.sub(r"\s+", " ", ar).strip()


def load_hcp_xlsx(xlsx_path: Path) -> list[tuple[str, str, int, str]]:
    """Parse HCP RGPH 2024 Excel file without external dependencies."""
    ns = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
    with zipfile.ZipFile(xlsx_path) as zf:
        root_ss = ET.fromstring(zf.read("xl/sharedStrings.xml"))
        strings = ["".join(t.text or "" for t in si.findall(".//s:t", ns)) for si in root_ss.findall("s:si", ns)]
        root_ws = ET.fromstring(zf.read("xl/worksheets/sheet1.xml"))

    rows = []
    for row in root_ws.findall(".//s:row", ns)[7:]:
        vals = []
        for cell in row.findall("s:c", ns):
            v = cell.find("s:v", ns)
            if v is None:
                vals.append("")
            elif cell.get("t") == "s":
                vals.append(strings[int(v.text)])
            else:
                vals.append(v.text or "")
        if len(vals) >= 7 and vals[6].startswith("6") and len(vals[6]) >= 5:
            rows.append((vals[6].strip(), vals[0].strip(), int(vals[3].strip()), vals[5].strip()))
    return rows


def run_psql(psql: str, env: dict, db: str, host: str, port: str, user: str, sql: str | None = None, file_path: Path | None = None) -> str:
    """Execute SQL or a SQL file via psql and return stdout."""
    cmd = [psql, "-h", host, "-p", port, "-U", user, "-d", db, "-v", "ON_ERROR_STOP=1"]
    if file_path is not None:
        cmd.extend(["-f", str(file_path)])
    else:
        cmd.extend(["-t", "-A", "-F", "\t", "-c", sql or ""])
    proc = subprocess.run(cmd, env=env, text=True, capture_output=True, encoding="utf-8", errors="replace")
    if proc.returncode != 0:
        print(proc.stderr, file=sys.stderr)
        raise RuntimeError(f"Echec psql (code {proc.returncode})")
    return proc.stdout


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

    # 1. Lecture des données brutes HCP
    hcp_files = sorted((ROOT / "donnees_brutes" / "hcp").glob("*.xlsx"))
    if not hcp_files:
        raise FileNotFoundError("Aucun fichier .xlsx trouve dans donnees_brutes/hcp/")
    print(f"[1/4] Lecture HCP brute : {hcp_files[0].name}")
    hcp_rows = load_hcp_xlsx(hcp_files[0])
    hcp_by_latin = {norm_latin(r[1]): r for r in hcp_rows if norm_latin(r[1])}
    hcp_by_ar = {norm_arabic(r[3]): r for r in hcp_rows if norm_arabic(r[3])}

    # 2. Appariement avec la table commune en base
    print("[2/4] Appariement administratif avec la table commune...")
    raw_communes = run_psql(psql, env, db, host, port, user, sql="SELECT id, nom FROM commune ORDER BY id;")
    values = []
    unmatched = []
    for line in raw_communes.strip().splitlines():
        cid_str, nom = line.split("\t", 1)
        n_lat = norm_latin(nom)
        n_ar = norm_arabic(nom)
        hit = hcp_by_latin.get(n_lat) or hcp_by_ar.get(n_ar)
        if not hit:
            close = difflib.get_close_matches(n_lat, hcp_by_latin.keys(), n=1, cutoff=0.8)
            if close:
                hit = hcp_by_latin[close[0]]
        if hit:
            values.append(f"({int(cid_str)}, '{hit[0]}', {hit[2]})")
        else:
            unmatched.append(nom)

    if values:
        update_sql = (
            "UPDATE commune AS c SET "
            "code_commune = v.code_hcp, "
            "densite_hab_km2 = ROUND((v.population / NULLIF(ST_Area(c.geom) / 1e6, 0))::NUMERIC, 2) "
            f"FROM (VALUES {', '.join(values)}) AS v(id, code_hcp, population) "
            "WHERE c.id = v.id;"
        )
        run_psql(psql, env, db, host, port, user, sql=update_sql)
    print(f"      Communes appariees : {len(values)} | Non appariees : {len(unmatched)}")

    # 3. Jointures spatiales (commune + zone_secours sur maille)
    print("[3/4] Execution des jointures spatiales (commune + zone_secours sur maille)...")
    print("      (Peut prendre 1 a 3 minutes pour ~2M de mailles...)")
    run_psql(psql, env, db, host, port, user, file_path=SQL_SPATIAL)

    # 4. Contrôle qualité final
    print("[4/4] Controle qualite final :")
    check_commune = run_psql(
        psql, env, db, host, port, user,
        sql="SELECT COUNT(*), COUNT(code_commune), COUNT(densite_hab_km2) FROM commune;"
    ).strip()
    check_maille = run_psql(
        psql, env, db, host, port, user,
        sql="SELECT COUNT(*), COUNT(commune_id), COUNT(zone_secours_id) FROM maille;"
    ).strip()
    check_desserte = run_psql(
        psql, env, db, host, port, user,
        sql="SELECT COALESCE(niveau_desserte, 'NULL'), COUNT(*) FROM maille GROUP BY 1 ORDER BY 2 DESC;"
    ).strip()
    print(f"      commune (total | code_commune | densite) : {check_commune}")
    print(f"      maille  (total | commune_id | zone_secours_id) : {check_maille}")
    print("      Repartition par niveau_desserte :")
    for row in check_desserte.splitlines():
        print(f"        - {row}")


if __name__ == "__main__":
    main()