# GeoAI — Cartographie et Modélisation du Risque d'Inondation (Grand Casablanca / Casablanca-Settat)

Projet GeoAI complet d'évaluation de la vulnérabilité aux inondations à l'échelle de la maille **100 m × 100 m** (**2 020 705 mailles**, **153 communes**) sur la région **Casablanca-Settat**, combinant analyse multicritère (**AHP**), apprentissage non supervisé (**K-Means & GMM**), contrôle qualité (**IQR**), base spatiale **PostGIS**, services **OGC** et **WebMap MapLibre GL**.

- **Système de coordonnées (analyse & PostGIS) :** `EPSG:26191` (Merchich / Nord Maroc)
- **Système de coordonnées (diffusion WebMap / GeoJSON) :** `EPSG:4326` (WGS 84)
- **Auteurs :** Siham Bouzagrar, Khawla Kadiri & Équipe Projet Geo-AI

---

## 1. Architecture Globale

```mermaid
flowchart LR
    subgraph S1["1. Sources Brutes"]
        DEM["MNT / DEM 30m"]
        OSM["OSM (Bâti, Routes, POI, Secours)"]
        HYD["Hydrographie & Oueds"]
        HCP["RGPH 2024 (HCP .xlsx)"]
    end

    subgraph S2["2. Prétraitement & GeoAI (Python)"]
        P13["Phases 1-3 : Acquisition, Découpage, Nettoyage"]
        P4M["Phase 4 : Mailles 100m & Normalisation (12 critères)"]
        AHP["AHP Hiérarchique (CR <= 0.10)"]
        CLU["Clustering K-Means & GMM (k=5)"]
        P5["Phase 5 : Contrôle Qualité (IQR) & Nettoyage"]
    end

    subgraph S3["3. Base Spatiale PostGIS (EPSG:26191)"]
        DB[("geoai_casablanca\nmaille, commune, bati,\nscore_risque, affectation_cluster")]
        Q2["06_enrichissement_Q2.py\n+ 06_jointures_spatiales.sql\n(commune_id, zone_secours)"]
        Q1["06_generalisation_agregation.sql\n(pub_commune_25k/100k/250k,\npub_maille_500m, pub_zones_gmm_100k)"]
        Q4["06_recommandations.py / .sql\n(R1..R5 : reco_zone, reco_point, reco_ligne)"]
    end

    subgraph S4["4. Diffusion OGC & WebMap"]
        PY["diffusion_ogc_server.py\nWMS / WFS / OGC API (:9000)"]
        DK["Docker Compose\npg_featureserv (:9001)\nGeoServer (:8080)"]
        MAP["WebMap MapLibre GL\nwebmap/index.html\n+ demo_recommandations.html"]
    end

    DEM & OSM & HYD --> P13 --> P4M --> AHP --> CLU --> P5
    P5 --> DB
    HCP --> Q2
    DB <--> Q2 --> Q1 --> Q4
    Q1 --> PY --> MAP
    Q4 --> MAP
    DB --> DK --> MAP
```

> Pour le schéma détaillé et les dictionnaires de couches, voir [Livrable_phase6/architecture_technique.md](Livrable_phase6/architecture_technique.md) et [Livrable_phase6/architecture_technique.drawio](Livrable_phase6/architecture_technique.drawio).

---

## 2. Structure du Dépôt

```text
geoai-inondation-casablanca/
├── donnees_brutes/           # DEM 30m, RGPH 2024 (.xlsx), OSM brut
├── donnees_decoupes/         # Couches découpées sur Casablanca-Settat
├── donnees_traitees/
│   ├── casablanca_settat_clean/  # GeoPackages nettoyés (EPSG:26191)
│   ├── rasters/                  # HAND, TWI, pente, dépressions, flux
│   ├── mailles/                  # Indicateurs 100m + normalisation
│   ├── ahp/                      # score_risque.csv, critere_ahp.csv, etc.
│   ├── clustering/               # affectation_cluster.csv, priorite_commune.csv
│   ├── generalisation/           # carto_multi_echelle.gpkg, métriques
│   └── recommandations/          # GeoJSON EPSG:4326 + JSON R1..R5
├── Livrable_phase1..6/       # Rapports, schémas MCD, notes de phase
├── scripts/                  # Notebooks et scripts Python/SQL (01 à 06)
├── services/                 # Serveur OGC Python & docker-compose.yml
└── webmap/                   # Application MapLibre GL + panneau R1..R5
```

---

## 3. Prérequis

### Logiciels requis
- **Python 3.10+** (recommandé : Anaconda / Miniconda)
- **PostgreSQL 14+ avec extension PostGIS 3.x** (`psql` dans le `PATH`)
- **GDAL / OGR** (`ogr2ogr` via OSGeo4W, QGIS ou Conda — requis pour `import_postgis.bat`)
- *(Optionnel)* **Docker & Docker Compose** pour exécuter `pg_featureserv` et `GeoServer`

### Dépendances Python principales
```bash
pip install numpy pandas geopandas shapely rasterio scikit-learn matplotlib seaborn scipy pyarrow jupyter
```

### Variables d'environnement PostgreSQL (optionnelles)
Si elles ne sont pas définies, les scripts utilisent par défaut :
```bash
PGHOST=localhost
PGPORT=5432
PGUSER=postgres
PGPASSWORD=<votre_mot_de_passe>
DB=geoai_casablanca
```
Sous Windows pour `Livrable_phase3/import_postgis.bat`, copier `config_local.example.bat` en `config_local.bat` et renseigner vos paramètres locaux.

---

## 4. Guide d'Exécution du Pipeline Complet

Exécuter les commandes depuis la **racine du dépôt** (`geoai-inondation-casablanca/`).

### Étape 1 — Acquisition, découpage et nettoyage (Phases 1 à 3)
Exécuter les notebooks dans l'ordre via Jupyter ou `nbconvert` :
```bash
jupyter nbconvert --to notebook --execute --inplace scripts/01_acquisition_donnees.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/02_decoupage_donneesOSM.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/03_nettoyage_geometries_pretraitement.ipynb
```

### Étape 2 — Modélisation Geo-AI : Mailles 100 m, AHP et Clustering (Phase 4)
```bash
jupyter nbconvert --to notebook --execute --inplace scripts/04_mailles_calculs_pretraitement.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/04_normalisation_mailles.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/04_ahp_inondation.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/04_clustering_inondation.ipynb
```
**Sorties clés :** `donnees_traitees/ahp/score_risque.csv`, `donnees_traitees/clustering/affectation_cluster.csv`, `priorite_commune.csv`.

### Étape 3 — Contrôle qualité & Correction des données (Phase 5)
```bash
jupyter nbconvert --to notebook --execute --inplace scripts/05_controle_qualite.ipynb
python scripts/corriger_donnees.py
```
**Sorties clés :** `Livrable_phase5/rapport_qualite_v1.md`, `Livrable_phase5/rapport_qualite_v2.md` (taux de correction $\ge 80\%$).

### Étape 4 — Création et alimentation de la base PostGIS
1. Créer le schéma et importer les couches vectorielles nettoyées :
```bat
Livrable_phase3\import_postgis.bat
```
2. Importer les variables des mailles, les scores AHP et les résultats du clustering (et calculer `bati_expose_m2`) :
```bash
python scripts/06_import_resultats_csv.py
```

### Étape 5 — Enrichissement, Généralisation et Recommandations (Phase 6)
1. **Jointures spatiales & appariement RGPH 2024 (Question 2) :**
```bash
python scripts/06_enrichissement_Q2.py
```
*(Si `06_enrichissement_Q2.py` cherche `07_jointures_spatiales.sql`, exécuter directement le SQL :)*
```bash
psql -h localhost -U postgres -d geoai_casablanca -v ON_ERROR_STOP=1 -f scripts/06_jointures_spatiales.sql
```
2. **Généralisation cartographique multi-échelle & agrégation (Question 1) :**
```bash
jupyter nbconvert --to notebook --execute --inplace scripts/06_generalisation_agregation.ipynb
psql -h localhost -U postgres -d geoai_casablanca -v ON_ERROR_STOP=1 -f scripts/06_generalisation_agregation.sql
```
3. **Calcul des 5 recommandations priorisées R1–R5 et export WebMap (Question 4) :**
```bash
python scripts/06_recommandations.py
```
**Sorties clés :** `donnees_traitees/generalisation/carto_multi_echelle.gpkg`, `donnees_traitees/recommandations/*.geojson`, `Livrable_phase6/note_recommandations.md`.

---

## 5. Lancement du Service de Diffusion OGC & de la WebMap (Question 3)

Deux modes de déploiement sont disponibles :

### Mode A — Serveur Python intégré (recommandé pour démonstration locale sans Docker)
```bash
python services/diffusion_ogc_server.py
```
- **WebMap MapLibre :** `http://localhost:9000/`
- **Panneau Recommandations :** `http://localhost:9000/demo_recommandations.html`
- **Services OGC exposés :** WMS (`GetCapabilities`, `GetMap`), WFS (`GetFeature`), OGC API Features (`/collections/.../items`).

### Mode B — Stack Docker (`pg_featureserv` + `GeoServer`)
```bash
docker compose -f services/docker-compose.yml up -d
```
- **`pg_featureserv` (OGC API Features sur PostGIS) :** `http://localhost:9001`
- **`GeoServer` (WMS / WFS) :** `http://localhost:8080/geoserver` (identifiants par défaut : `admin` / `geoserver`, données montées dans `/opt/geoserver_data/data/geoai_data`).

---

## 6. Limites Connues & Points à Finaliser avant Soutenance

1. **Bug de chemin SQL dans `06_enrichissement_Q2.py` (ligne 25) :** la variable `SQL_SPATIAL` pointe vers `scripts/07_jointures_spatiales.sql` alors que le fichier présent dans le dépôt est `scripts/06_jointures_spatiales.sql`.
2. **Intégration des recommandations dans la WebMap principale :** `webmap/recommandations.js` et `recommandations.css` sont actuellement branchés dans `webmap/demo_recommandations.html` et restent à intégrer directement dans `webmap/index.html`.
3. **Orchestrateur unique (Question 5) :** les scripts `01` à `06` sont chacun rejouables individuellement, mais un script maître unique (ex. `run_pipeline.py`) reste à ajouter pour enchaîner toute la chaîne en une seule commande.
