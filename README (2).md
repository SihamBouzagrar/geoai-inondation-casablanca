# GeoAI — Cartographie et modélisation du risque d'inondation (région Casablanca-Settat)

Projet GeoAI d'évaluation du risque d'inondation à l'échelle de la maille **100 m × 100 m** (**2 020 705 mailles**, **153 communes**) sur la région **Casablanca-Settat**. Il combine une analyse multicritère (**AHP**), un apprentissage non supervisé (**K-Means et GMM**), un contrôle qualité (**IQR**), une base spatiale **PostGIS**, des services **OGC** et une **WebMap MapLibre GL**.

- **Système de coordonnées (analyse et PostGIS) :** `EPSG:26191` (Merchich / Nord Maroc)
- **Système de coordonnées (diffusion WebMap / GeoJSON) :** `EPSG:4326` (WGS 84)
- **Équipe :** Siham BOUZAGRAR · Othman BOUADDI · Imane JARDINI · Khawla KADIRI · Mohammed Amine HAFID

---

## Sommaire

1. [Architecture globale](#1-architecture-globale)
2. [Structure du dépôt](#2-structure-du-dépôt)
3. [Prérequis](#3-prérequis)
4. [Guide d'exécution du pipeline complet](#4-guide-dexécution-du-pipeline-complet)
5. [Diffusion OGC et WebMap](#5-diffusion-ogc-et-webmap)
6. [Limites connues](#6-limites-connues)
7. [Lancement automatique avec `lancer_projet.bat`](#7-lancement-automatique-avec-lancer_projetbat)

---

## 1. Architecture globale

```mermaid
flowchart LR
    subgraph S1["1. Sources brutes"]
        DEM["MNT 30 m"]
        OSM["OSM (bâti, routes, POI, secours)"]
        HYD["Cours d'eau OSM (oueds)"]
        HCP["RGPH 2024 (HCP .xlsx)"]
    end

    subgraph S2["2. Prétraitement et GeoAI (Python)"]
        P13["Phases 1-3 : acquisition, découpage, nettoyage"]
        P4M["Phase 4 : mailles 100 m et normalisation (12 critères)"]
        AHP["AHP hiérarchique (CR <= 0,10)"]
        CLU["Clustering K-Means et GMM"]
        P5["Phase 5 : contrôle qualité (IQR) et correction"]
    end

    subgraph S3["3. Base spatiale PostGIS (EPSG:26191)"]
        DB[("geoai_casablanca\nmaille, commune, bati,\nscore_risque, affectation_cluster")]
        Q2["06_enrichissement_Q2.py\n+ 06_jointures_spatiales.sql\n(commune_id, zone_secours)"]
        Q1["06_generalisation_agregation.sql\n(pub_commune_25k/100k/250k,\npub_maille_500m, pub_zones_gmm_100k)"]
        Q4["06_recommandations.py / .sql\n(R1..R5 : reco_zone, reco_point, reco_ligne)"]
    end

    subgraph S4["4. Diffusion OGC et WebMap"]
        PY["diffusion_ogc_server.py\nWMS / WFS / OGC API (:9000)"]
        MAP["WebMap MapLibre GL\nwebmap/index.html\n+ demo_recommandations.html"]
    end

    DEM & OSM & HYD --> P13 --> P4M --> AHP --> CLU --> P5
    P5 --> DB
    HCP --> Q2
    DB <--> Q2 --> Q1 --> Q4
    Q1 --> PY --> MAP
    Q4 --> MAP
```

> Schéma détaillé et dictionnaires de couches : [Livrable_phase6/architecture_technique.md](Livrable_phase6/architecture_technique.md) et [Livrable_phase6/architecture_technique.drawio](Livrable_phase6/architecture_technique.drawio).

---

## 2. Structure du dépôt

```text
geoai-inondation-casablanca/
├── donnees_brutes/               # MNT 30 m, RGPH 2024 (.xlsx), OSM brut
├── donnees_decoupes/             # Couches découpées sur Casablanca-Settat
├── donnees_traitees/
│   ├── casablanca_settat_clean/  # GeoPackages nettoyés (EPSG:26191)
│   ├── rasters/                  # HAND, TWI, pente, dépressions, flux
│   ├── mailles/                  # Indicateurs 100 m et normalisation
│   ├── ahp/                      # score_risque.csv, critere_ahp.csv, etc.
│   ├── clustering/               # affectation_cluster.csv, priorite_commune.csv
│   ├── generalisation/           # carto_multi_echelle.gpkg, métriques
│   └── recommandations/          # GeoJSON EPSG:4326 et JSON R1..R5
├── Livrable_phase1..6/           # Rapports, schémas MCD, notes de phase
├── scripts/                      # Notebooks et scripts Python / SQL (01 à 06)
├── services/                     # Serveur OGC Python
├── webmap/                       # Application MapLibre GL et panneau R1..R5
├── lancer_projet.bat             # Lanceur Windows (voir section 7)
└── README.md
```

---

## 3. Prérequis

### Logiciels requis

- **Python 3.10 ou plus** (recommandé : Anaconda / Miniconda)
- **PostgreSQL 14 ou plus, avec l'extension PostGIS 3.x** (`psql` dans le `PATH`)
- **GDAL / OGR** (`ogr2ogr` via QGIS, OSGeo4W ou Conda), requis pour `import_postgis.bat`

### Dépendances Python

```bash
pip install numpy pandas geopandas shapely rasterio scikit-learn scikit-image pysheds networkx matplotlib seaborn scipy pyarrow jupyter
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

Sous Windows, pour `Livrable_phase3/import_postgis.bat`, copier `config_local.example.bat` en `config_local.bat` et renseigner vos paramètres locaux (ce fichier n'est pas versionné).

---

## 4. Guide d'exécution du pipeline complet

Exécuter les commandes depuis la **racine du dépôt** (`geoai-inondation-casablanca/`). Sous Windows, toutes ces étapes peuvent aussi être lancées depuis le menu de `lancer_projet.bat` (voir [section 7](#7-lancement-automatique-avec-lancer_projetbat)).

### Étape 1 — Acquisition, découpage et nettoyage (phases 1 à 3)

```bash
jupyter nbconvert --to notebook --execute --inplace scripts/01_acquisition_donnees.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/02_decoupage_donneesOSM.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/03_nettoyage_geometries_pretraitement.ipynb
```

### Étape 2 — Modélisation GeoAI : mailles 100 m, AHP et clustering (phase 4)

```bash
jupyter nbconvert --to notebook --execute --inplace scripts/04_mailles_calculs_pretraitement.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/04_normalisation_mailles.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/04_ahp_inondation.ipynb
jupyter nbconvert --to notebook --execute --inplace scripts/04_clustering_inondation.ipynb
```

**Sorties clés :** `donnees_traitees/ahp/score_risque.csv`, `donnees_traitees/clustering/affectation_cluster.csv`, `priorite_commune.csv`.

### Étape 3 — Contrôle qualité et correction des données (phase 5)

```bash
jupyter nbconvert --to notebook --execute --inplace scripts/05_controle_qualite.ipynb
python scripts/corriger_donnees.py
```

**Sorties clés :** `Livrable_phase5/rapport_qualite_v1.md`, `Livrable_phase5/rapport_qualite_v2.md` (taux de correction ≥ 80 %).

### Étape 4 — Création et alimentation de la base PostGIS

1. Créer le schéma et importer les couches vectorielles nettoyées :

   ```bat
   Livrable_phase3\import_postgis.bat
   ```

2. Importer les variables des mailles, les scores AHP et les résultats du clustering (et calculer `bati_expose_m2`) :

   ```bash
   python scripts/06_import_resultats_csv.py
   ```

### Étape 5 — Enrichissement, généralisation et recommandations (phase 6)

1. **Jointures spatiales et appariement RGPH 2024 (question 2) :**

   ```bash
   python scripts/06_enrichissement_Q2.py
   ```

   Si `06_enrichissement_Q2.py` cherche `07_jointures_spatiales.sql`, exécuter directement le SQL :

   ```bash
   psql -h localhost -U postgres -d geoai_casablanca -v ON_ERROR_STOP=1 -f scripts/06_jointures_spatiales.sql
   ```

2. **Généralisation cartographique multi-échelle et agrégation (question 1) :**

   ```bash
   jupyter nbconvert --to notebook --execute --inplace scripts/06_generalisation_agregation.ipynb
   psql -h localhost -U postgres -d geoai_casablanca -v ON_ERROR_STOP=1 -f scripts/06_generalisation_agregation.sql
   ```

3. **Calcul des 5 recommandations priorisées R1–R5 et export WebMap (question 4) :**

   ```bash
   python scripts/06_recommandations.py
   ```

**Sorties clés :** `donnees_traitees/generalisation/carto_multi_echelle.gpkg`, `donnees_traitees/recommandations/*.geojson`, `Livrable_phase6/note_recommandations.md`.

---

## 5. Diffusion OGC et WebMap

### Serveur OGC Python intégré

```bash
python services/diffusion_ogc_server.py
```

- **WebMap MapLibre et services OGC :** `http://localhost:9000/`
- **Services exposés :** WMS (`GetCapabilities`, `GetMap`), WFS (`GetFeature`), OGC API Features (`/collections/.../items`).

### Panneau des recommandations R1–R5

Le serveur OGC ne sert pas la page `demo_recommandations.html`. La lancer avec un serveur web local, depuis la racine du dépôt :

```bash
python -m http.server 8000
```

- **Recommandations priorisées :** `http://localhost:8000/webmap/demo_recommandations.html`

> La démonstration ne nécessite pas la base de données : elle lit les fichiers déjà présents dans `donnees_traitees/`.

---

## 6. Limites connues

1. **Intégration des recommandations dans la WebMap principale :** `webmap/recommandations.js` et `recommandations.css` sont branchés dans `webmap/demo_recommandations.html` et restent à intégrer directement dans `webmap/index.html`.
2. **Distance aux secours dans R1 :** la recommandation R1 utilise la distance à vol d'oiseau jusqu'au point de secours OSM le plus proche (50 points pour toute la région), alors que la variable `distance_secours` de l'AHP est une distance par le réseau routier (Dijkstra).
3. **Orchestrateur unique (question 5) :** les scripts `01` à `06` restent rejouables un par un. Sous Windows, `lancer_projet.bat` les enchaîne dans l'ordre (voir [section 7](#7-lancement-automatique-avec-lancer_projetbat)).

---

## 7. Lancement automatique avec `lancer_projet.bat`

Le lanceur `lancer_projet.bat` exécute les scripts du projet sous Windows, dans l'ordre de la [section 4](#4-guide-dexécution-du-pipeline-complet), à partir d'un menu.

### 7.1 Démarrage

1. Vérifier que `lancer_projet.bat` se trouve à la **racine du dépôt**, à côté de `README.md` et du dossier `scripts`.
2. Installer les dépendances Python de la [section 3](#3-prérequis), une seule fois.
3. **Double-cliquer** sur `lancer_projet.bat`. Le menu suivant s'affiche :

   ```
   1. Phases 1 a 3 : acquisition, decoupage, nettoyage
   2. Phase 4      : mailles 100 m, normalisation, AHP, clustering
   3. Phase 5      : controle qualite et correction des donnees
   4. Base PostGIS : creation de la base et import des resultats
   5. Phase 6      : enrichissement, generalisation, recommandations
   6. Demo         : serveur OGC + carte web (ouvre le navigateur)

   7. TOUT lancer dans l'ordre (1 a 5), puis la demo
   0. Quitter
   ```

4. Taper le numéro de l'étape, puis **Entrée**.

> Le lanceur ajoute automatiquement `psql` (PostgreSQL) et `ogr2ogr` (QGIS) au `PATH` s'ils sont installés aux emplacements par défaut (`C:\Program Files\PostgreSQL\...` et `C:\Program Files\QGIS ...`).

### 7.2 Contenu de chaque choix

| Choix | Étape | Scripts exécutés |
| --- | --- | --- |
| 1 | Acquisition, découpage, nettoyage | `01_acquisition_donnees.ipynb`, `02_decoupage_donneesOSM.ipynb`, `03_nettoyage_geometries_pretraitement.ipynb` |
| 2 | GeoAI : mailles, AHP, clustering | `04_mailles_calculs_pretraitement.ipynb`, `04_normalisation_mailles.ipynb`, `04_ahp_inondation.ipynb`, `04_clustering_inondation.ipynb` |
| 3 | Contrôle qualité | `05_controle_qualite.ipynb`, `corriger_donnees.py` |
| 4 | Base PostGIS | `Livrable_phase3\import_postgis.bat`, `06_import_resultats_csv.py` |
| 5 | Diffusion et recommandations | `06_enrichissement_Q2.py`, `06_generalisation_agregation.ipynb` et `.sql`, `06_recommandations.py` |
| 6 | Démonstration | `services\diffusion_ogc_server.py` (port 9000) et un serveur web (port 8000) |
| 7 | Tout | Choix 1 à 5 dans l'ordre, puis la démonstration |

### 7.3 Pendant l'exécution

- Pour les étapes 4 et 5, le lanceur demande **une seule fois** le mot de passe PostgreSQL de l'utilisateur `postgres`.
- Chaque script affiche **OK** ou **ERREUR**, puis un bilan s'affiche à la fin de l'étape.
- L'étape 4 demande une confirmation (O/N), car `import_postgis.bat` peut **supprimer puis recréer** la base `geoai_casablanca`.
- Les étapes 1 et 2 peuvent être **longues** : téléchargement des données, puis calculs sur 2 020 705 mailles.

### 7.4 Résultats

| Où | Quoi |
| --- | --- |
| `executions\` | Copie de chaque notebook exécuté, avec ses résultats (les notebooks du dépôt ne sont pas modifiés) |
| `executions\journal_AAAAMMJJ_HHMMSS.txt` | Journal détaillé de l'exécution et des erreurs |
| `donnees_traitees\` | Données produites (mailles, scores AHP, clustering, recommandations) |
| `Livrable_phase5\` | Rapports de contrôle qualité |

### 7.5 Démonstration (choix 6)

Le lanceur ouvre deux fenêtres de serveur (à laisser ouvertes) et le navigateur :

| Page | Adresse |
| --- | --- |
| Carte web et services OGC | `http://localhost:9000/` |
| Recommandations priorisées | `http://localhost:8000/webmap/demo_recommandations.html` |

Pour arrêter la démonstration, fermer les deux fenêtres noires des serveurs.

### 7.6 En cas de problème

| Message | Solution |
| --- | --- |
| « Ce fichier doit être placé à la racine du projet » | Déplacer `lancer_projet.bat` à côté de `README.md` |
| `'python' n'est pas reconnu` | Installer Python en cochant « Add Python to PATH », ou lancer depuis l'invite Anaconda |
| `No module named ...` | Relancer la commande `pip install` de la [section 3](#3-prérequis) |
| `psql` ou `ogr2ogr` introuvable | Vérifier l'installation de PostgreSQL et de QGIS |
| Erreur de mot de passe PostgreSQL | Relancer le lanceur et ressaisir le mot de passe |
| Port 9000 ou 8000 déjà utilisé | Fermer les anciennes fenêtres de serveur, puis relancer le choix 6 |
| Une étape affiche ERREUR | Ouvrir le journal dans `executions\` pour voir le détail |
