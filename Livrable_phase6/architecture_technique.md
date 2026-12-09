# Architecture Technique — Projet GeoAI Inondation Casablanca-Settat

**Phase 6 — Question 6 : Documentation technique finale**  
**Base de données :** `geoai_casablanca` (PostgreSQL / PostGIS)  
**CRS d'analyse :** `EPSG:26191` (Merchich / Nord Maroc) · **CRS WebMap :** `EPSG:4326` (WGS 84)

---

## 1. Vue d'Ensemble de l'Architecture

L'architecture suit une chaîne linéaire en **4 couches** :

```mermaid
flowchart TB
    subgraph C1["Couche 1 — Acquisition & Données Brutes"]
        A1["DEM Grand Casablanca 30m\n(GeoTIFF)"]
        A2["OpenStreetMap\n(Bâti, Routes, POI, Secours, Oueds)"]
        A3["Hydrographie CartoMaroc\n(Oueds, Dayas, Bassins)"]
        A4["HCP RGPH 2024\n(Population légale .xlsx)"]
    end

    subgraph C2["Couche 2 — Traitement GeoAI & Contrôle Qualité (Python)"]
        B1["01-03 : Découpage & Nettoyage\n(EPSG:26191, géométries valides)"]
        B2["04 : Mailles 100m (2 020 705)\n& Normalisation [0,1] (12 critères)"]
        B3["04 : AHP Hiérarchique\n(CR = 0.00498 <= 0.10)"]
        B4["04 : Clustering K-Means & GMM\n(k = 5, 153 communes)"]
        B5["05 : Contrôle Qualité (IQR)\n& Correction (>= 80% anomalies)"]
    end

    subgraph C3["Couche 3 — Stockage & Traitements PostGIS"]
        P1[("Base geoai_casablanca\nTables sources & résultats")]
        P2["Q2 : Enrichissement & Jointures\n(commune_id, zone_secours Voronoï,\ndistance_secours_m, RGPH 2024)"]
        P3["Q1 : Généralisation & Agrégation\n(pub_commune_25k/100k/250k,\npub_maille_500m, pub_zones_gmm_100k)"]
        P4["Q4 : Recommandations R1..R5\n(reco_zone, reco_point, reco_ligne)"]
    end

    subgraph C4["Couche 4 — Diffusion OGC & Visualisation WebMap"]
        D1["Serveur Python OGC\ndiffusion_ogc_server.py (:9000)\nWMS / WFS / OGC API Features"]
        D2["Stack Docker Compose\npg_featureserv (:9001)\nGeoServer (:8080)"]
        D3["WebMap MapLibre GL v4.7.1\nwebmap/index.html\n+ webmap/demo_recommandations.html"]
    end

    A1 & A2 & A3 --> B1 --> B2 --> B3 --> B4 --> B5
    B5 --> P1
    A4 --> P2
    P1 <--> P2 --> P3 --> P4
    P3 --> D1 --> D3
    P4 --> D3
    P1 --> D2 --> D3
```

---

## 2. Détail des Couches & Flux de Données

### 2.1 Couche 1 — Données Sources
| Source | Format | Contenu principal | Destination |
|---|---|---|---|
| DEM 30 m | GeoTIFF | Altitude, pente, HAND, TWI, flux, dépressions | `donnees_traitees/rasters/` |
| OSM / Overpass | GeoPackage / JSON | Bâti (`84 962` polygones), routes, POI, `50` points secours | `donnees_traitees/casablanca_settat_clean/` |
| CartoMaroc | GeoPackage | Réseau hydrographique, bassins, lacs/dayas | `donnees_traitees/hydrographie/` |
| HCP RGPH 2024 | Excel (`.xlsx`) | Population légale et densité communale | `06_enrichissement_Q2.py` → table `commune` |

### 2.2 Couche 2 — Pipeline Python Geo-AI & Qualité
- **Maillage 100 m × 100 m :** `2 020 705` mailles couvrant `153` communes (`EPSG:26191`).
- **12 critères normalisés `[0, 1]` :**
  - *Aléa (8) :* `hand_moy`, `flux_max_log`, `twi_moy`, `distance_oued`, `depression_moy`, `ruissel_moy`, `pct_impermeable`, `pente_moy`.
  - *Vulnérabilité (4) :* `densite_bati`, `densite_routes`, `indice_equip`, `distance_secours`.
- **AHP Hiérarchique (`04_ahp_inondation.ipynb`) :** Ratio de cohérence `CR <= 0.10` validé ; produit `score_risque.csv` (classes 1 à 5).
- **Clustering (`04_clustering_inondation.ipynb`) :** Modèles K-Means et GMM (`k = 5`) ; produit `affectation_cluster.csv` (`4 041 410` lignes = 2 modèles × 2 020 705 mailles) et `priorite_commune.csv`.
- **Contrôle Qualité (`05_controle_qualite*.ipynb`, `corriger_donnees.py`) :** Audit complétude/cohérence + détection d'outliers par méthode **IQR** + relecture métier (conservation des anomalies réelles : centre urbain dense, zones côtières, fonds de vallée).

### 2.3 Couche 3 — Base Spatiale PostGIS (`geoai_casablanca`)
| Étape | Script | Tables créées / enrichies |
|---|---|---|
| Schéma & Vecteurs | `Livrable_phase3/import_postgis.bat` | `commune`, `bati`, `route`, `cours_eau`, `occupation_sol`, `equipement_poi`, `infrastructure_secours`, `maille` |
| Import résultats | `scripts/06_import_resultats_csv.py` | `calcul_ahp`, `critere_ahp`, `score_risque`, `modele_clustering`, `cluster_typologie`, `affectation_cluster`, `priorite_commune` |
| Enrichissement (Q2) | `06_enrichissement_Q2.py` + `06_jointures_spatiales.sql` | `zone_secours` (Voronoï), `maille.commune_id`, `maille.zone_secours_id`, `distance_secours_m`, `niveau_desserte` |
| Généralisation (Q1) | `06_generalisation_agregation.sql` | `pub_commune_25k`, `pub_commune_100k`, `pub_commune_250k`, `pub_zone_secours`, `pub_maille_500m`, `pub_zones_gmm_100k`, `pub_commune_equipements` |
| Recommandations (Q4) | `06_recommandations.py` + `06_recommandations.sql` | `param_recommandation`, `reco_zone`, `reco_point`, `reco_ligne` → export GeoJSON `EPSG:4326` |

### 2.4 Couche 4 — Diffusion OGC & WebMap
| Service / Interface | Technologie | Port / URL | Rôle |
|---|---|---|---|
| Serveur Python intégré | `services/diffusion_ogc_server.py` | `http://localhost:9000/` | Sert la WebMap + expose WMS, WFS, OGC API Features depuis `carto_multi_echelle.gpkg` |
| `pg_featureserv` | Docker (`pramsey/pg_featureserv`) | `http://localhost:9001` | Expose directement les tables/vues PostGIS en OGC API Features |
| `GeoServer` | Docker (`osgeo/geoserver:2.25.2`) | `http://localhost:8080/geoserver` | Diffusion WMS / WFS des GeoPackages et couches PostGIS |
| WebMap interactive | MapLibre GL JS v4.7.1 (`webmap/`) | `index.html`, `demo_recommandations.html` | Navigation par commune, changement de fond, opacité, légende, popups, panneau R1–R5 |

---

## 3. Choix d'Architecture & Bonnes Pratiques

1. **Séparation CRS analyse vs diffusion :** calculs métriques exacts en `EPSG:26191` dans Python/PostGIS, reprojection à la volée vers `EPSG:4326` uniquement pour les GeoJSON/tuiles MapLibre.
2. **Généralisation multi-échelle :** trois niveaux de tolérance (`5 m` à 1:25k, `35 m` à 1:100k, `150 m` à 1:250k) avec préservation topologique (`ST_SimplifyPreserveTopology` / `coverage_simplify`, `0 m²` de chevauchement).
3. **Paramétrage centralisé :** tables `param_diffusion` et `param_recommandation` dans PostGIS permettant de rejouer les seuils sans modifier les requêtes.
4. **Double mode de diffusion :** conteneurs Docker standard (`pg_featureserv` + `GeoServer`) pour la production, doublés d'un serveur Python autonome sans dépendance externe pour la soutenance.
