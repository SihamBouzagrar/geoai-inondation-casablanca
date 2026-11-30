# Définition Formelle d'une Donnée « Conforme »
## Projet Geo-AI : Risque d'Inondation & Vulnérabilité — Région Casablanca-Settat
**Norme de référence internationale :** ISO 19157 (Qualité des données géographiques)  
**Livrable :** Phase 5 — Contrôle Qualité (Consigne 1 du Cahier des Charges)  

---

### 1. Contexte & Objectif
Dans le cadre de la modélisation du risque d'inondation par approche multicritère (AHP) et Machine Learning spatial (GMM / K-Means), la chaîne de traitement manipule plus de **2 millions de mailles de 100 m**, 12 critères dérivés de modèles numériques de terrain (DEM) et de données vectorielles (OSM, HCP), ainsi que 153 entités communales.

Pour garantir l'intégrité scientifique et l'exploitabilité décisionnelle des résultats, une **donnée conforme** doit satisfaire strictement aux critères des cinq dimensions de la norme ISO 19157 définies ci-dessous.

---

### 2. Les 5 Dimensions de Conformité (ISO 19157)

#### 2.1. Complétude (Taux d'omission et de commission)
* **Mailles 100 m (Couche d'analyse)** :
  * **Seuil d'omission :** Strictement **0% de valeurs manquantes (NaN)** sur l'identifiant unique `id` et sur les 12 variables explicatives normalisées dans le fichier consolidé de production (`mailles_100m_normalisees.csv` et `.parquet`).
  * **Volume attendu :** 2 020 705 mailles couvrant l'emprise utile de la région.
  * **Rattachement administratif :** 100% des mailles doivent avoir une commune parente (0 maille orpheline sur les 153 communes).
* **Entités vectorielles** :
  * 0 entité géométrique nulle (`geometry IS NULL`) ou géométrie vide (`ST_IsEmpty = True`).
* **Infrastructures et réseaux** :
  * Les mailles rurales dépourvues de réseau routier doivent obligatoirement être renseignées par une densité nulle (`0.0`) et non par une valeur indéfinie (`NaN`).

#### 2.2. Cohérence Logique & Domaine de Validité
* **Cohérence de domaine (Intervalles de normalisation)** :
  * Toute variable normalisée (ex. `densite_bati`, `pct_impermeable`, `twi_moy`, `hand_moy`) doit être strictement bornée dans l'intervalle réel :
    $$V_i \in [0{,}0 \ ; \ 1{,}0]$$
  * Aucun dépassement n'est toléré (seuil d'infraction : **0 valeur hors bornes**).
* **Cohérence des nomenclatures ordinales et catégorielles** :
  * Les classes de risque AHP appartiennent strictement à l'ensemble : $\{1, 2, 3, 4, 5\}$.
  * Les priorités d'intervention communales appartiennent strictement à : $\{1, 2, 3, 4\}$.
* **Cohérence probabiliste (Modèle GMM)** :
  * Pour chaque maille $x$, la somme des probabilités d'appartenance aux composantes gaussiennes doit respecter :
    $$\sum_{k=1}^K P(C_k \mid x) = 1{,}00 \pm 10^{-5}$$
* **Cohérence mathématique multicritère (Saaty)** :
  * Le ratio de cohérence de la matrice des comparaisons par paires AHP doit vérifier :
    $$CR \le 0{,}10 \quad (\text{Validé à } CR = 0{,}00498)$$

#### 2.3. Exactitude Géométrique & Topologique
* **Système de Coordonnées de Référence (CRS)** :
  * Toutes les couches vectorielles et rasters doivent être configurées dans le système officiel légal :
    $$\mathbf{EPSG:26191} \quad (\text{Merchich / Nord Maroc — Coordonnées projetées métriques})$$
* **Validité topologique** :
  * 100% des géométries vectorielles (mailles polygonales, réseau d'eau, limites communales) doivent être topologiquement valides au sens de l'OGC :
    $$\text{ST\_IsValid}(\text{geometry}) = \mathbf{True}$$
  * Zéro auto-intersection, zéro boucle fermée inversée.

#### 2.4. Exactitude Thématique & Discrimination ML
* **Fiabilité prédictive** :
  * L'accord du modèle Geo-AI avec la référence experte sur le jeu de test spatialement disjoint doit surpasser significativement la baseline naïve :
    $$\text{F1-score macro (GMM)} > \text{F1-score macro (Naïf)} \quad (0{,}4467 \text{ vs } 0{,}1728)$$

#### 2.5. Résolution Spatiale & Échelle
* **Granularité unitaire :** Maille carrée régulière de $100\text{ m} \times 100\text{ m} = 1\text{ hectare}$ ($0{,}01\text{ km}^2$).
* **Contrôle de couverture communale :** Pour chaque commune, le ratio entre la surface couverte par la somme de ses mailles et sa surface officielle doit respecter :
  $$\text{Couverture} = \frac{N_{\text{mailles}} \times 0{,}01\text{ km}^2}{\text{Surface}_{\text{commune}}} \in [99{,}5\,\% \ ; \ 100{,}5\,\%]$$

---

### 3. Matrice Récapitulative des Seuils de Tolérance

| Critère de Qualité | Indicateur Mesuré | Règle / Seuil de Tolérance | Statut Projet |
| :--- | :--- | :---: | :---: |
| **Complétude attributaire** | NaN sur variables normalisées | **Strictement 0** | ✅ 100% Conforme |
| **Complétude spatiale** | Mailles sans commune | **Strictement 0** | ✅ 0 orpheline |
| **Domaine de validité** | Dépassement bornes $[0, 1]$ | **0 valeur** | ✅ Corrigé v2 |
| **Cohérence Saaty** | Ratio de Cohérence $CR$ | $\le 0{,}10$ | ✅ $CR = 0{,}005$ |
| **Système de projection** | Code EPSG | **EPSG:26191** | ✅ 100% Conforme |
| **Topologie vectorielle** | Géométries invalides | **0 entité** | ✅ 100% Conforme |
