# Formulation du Problème Geo-AI

**Projet :** Évaluation et typologie du risque d'inondation urbaine — région Casablanca-Settat
**CRS de référence :** EPSG:26191 (Merchich / Nord Maroc)
**Notebook de référence :** `scripts/04_clustering_inondation.ipynb`

---

## 1. Énoncé formel et paradigme d'apprentissage

Le problème est formalisé comme une tâche d'**apprentissage spatial non supervisé (clustering / typologie multicritère)**, articulée avec une **évaluation multicritère experte (AHP — Analytic Hierarchy Process)**.

* **Type de tâche :** partitionnement non supervisé de mailles en types de risque, puis classement ordinal des types en priorités P1 à P4. Il ne s'agit ni d'une prédiction d'événements observés, ni d'une détection d'objets, ni d'une segmentation d'images : les entrées sont des attributs tabulaires dérivés de couches raster et vectorielles.
* **Modèles retenus :**
  * **Baseline :** K-Means ($k = 4$, `n_init = 10`, initialisation k-means++).
  * **Modèle principal :** GMM — Gaussian Mixture Model ($k = 4$, covariance pleine *full*, `n_init = 3`, `reg_covar = 1e-4`).
  * $k$ et la covariance sont choisis par validation croisée spatiale dans le train (section 4), pas fixés a priori.
* **Support géographique :** maille régulière carrée de 100 m × 100 m (1 ha).
* **Volumétrie :** 2 020 705 mailles couvrant la région Casablanca-Settat, toutes complètes (aucune maille écartée pour valeur manquante). L'analyse communale porte sur 153 communes.
* **Rôle de l'AHP :** (1) pondérer les variables avant le clustering (chaque variable est multipliée par $\sqrt{w_i}$), (2) ordonner les clusters en priorités (score AHP moyen décroissant), (3) fournir la référence d'évaluation supervisée.

---

## 2. Variables cibles (sorties)

| Variable | Type | Origine | Signification |
|---|---|---|---|
| **`score_ahp`** | Continu $\in [0, 1]$ | AHP, $Y = \sum w_i X_i$ | Score synthétique de risque d'inondation (référence d'expert). |
| **`classe_ahp`** | Ordinal $\in \{1,\dots,5\}$ | Discrétisation du score AHP | 1 = très faible … 5 = très élevé. Pour l'évaluation avec $k = 4$, elle est regroupée en 4 classes (1 et 2 fusionnées, 3→2, 4→3, 5→4). |
| **`cluster_id`** | Catégoriel, $k = 4$ par modèle | K-Means (id 1 à 4), GMM (id 5 à 8) | Type de risque découvert par les données. |
| **`priorite`** | Ordinal $\in \{1,\dots,4\}$ | Rang du cluster par score AHP moyen | **1 = plus urgent** (attention : l'échelle est inverse de `classe_ahp`). |
| **`probabilite`** | Continu $\in [0, 1]$ | GMM : $P(C_k \mid \text{maille})$ ; K-Means : 1 | Certitude d'appartenance au cluster attribué. |
| **`indice_priorite`, `rang_priorite`** | Continu / entier | Agrégation par commune | Priorisation des 153 communes (voir section 6). |

### Typologie obtenue (GMM, modèle principal)

Les clusters ne sont pas définis a priori : chacun est nommé d'après sa variable dominante (score z le plus élevé de son profil moyen). Effectifs sur les 2 020 705 mailles de la région.

| Priorité | Cluster | Libellé | Score AHP moyen | Mailles (région) | Part |
|---|---|---|---|---|---|
| P1 | 7 | Risque très élevé — dominante `twi_moy` | 0,424 | 257 077 | 12,7 % |
| P2 | 8 | Risque élevé — dominante `pct_impermeable` | 0,404 | 45 534 | 2,3 % |
| P3 | 6 | Risque modéré — dominante `distance_oued` | 0,345 | 538 127 | 26,6 % |
| P4 | 5 | Risque faible — dominante `hand_moy` | 0,342 | 1 179 967 | 58,4 % |

La priorité 4 (rang le plus faible) reçoit toujours l'intervention « Surveillance et entretien courant ». Les autres reçoivent une intervention type choisie d'après la famille de leur variable dominante :

| Priorité | Famille de la dominante | Intervention type |
|---|---|---|
| P1 | hydro (`twi_moy`) | Aménagement hydraulique : curage, bassins de rétention, renforcement du drainage |
| P2 | sol (`pct_impermeable`) | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| P3 | oued (`distance_oued`) | Protection des berges et zones tampons le long des oueds |
| P4 | — | Surveillance et entretien courant |

### Typologie de la baseline (K-Means)

| Priorité | Cluster | Libellé | Score AHP moyen | Mailles (région) |
|---|---|---|---|---|
| P1 | 4 | Risque très élevé — dominante `flux_max_log` | 0,415 | 394 982 |
| P2 | 3 | Risque élevé — dominante `distance_oued` | 0,400 | 204 736 |
| P3 | 2 | Risque modéré — dominante `distance_secours` | 0,350 | 571 437 |
| P4 | 1 | Risque faible — dominante `pct_impermeable` | 0,318 | 849 550 |

Les deux partitions diffèrent nettement : l'ARI entre K-Means et GMM sur le test vaut 0,221.

---

## 3. Variables explicatives (matrice des features $X$)

Chaque maille est décrite par 12 critères normalisés sur $[0, 1]$, orientés pour que **1 corresponde au niveau de risque le plus défavorable**. Le vecteur d'entrée du clustering est $X = V \cdot \sqrt{w}$, où $V$ est la matrice orientée et $w$ les poids AHP.

```mermaid
flowchart TD
    A["Vecteur de features X (maille 100 m, 12 critères)"] --> B["1. Relief et hydrologie (MNT 30 m)"]
    A --> C["2. Occupation du sol et ruissellement"]
    A --> D["3. Contexte spatial et réseaux"]
    A --> E["4. Exposition et secours"]

    B --> B1["hand_moy (déjà inversé en amont)"]
    B --> B2["pente_moy (déjà inversé en amont)"]
    B --> B3["twi_moy"]
    B --> B4["depression_moy"]
    B --> B5["flux_max_log"]

    C --> C1["pct_impermeable"]
    C --> C2["ruissel_moy"]

    D --> D1["distance_oued (inversé au chargement)"]

    E --> E1["densite_bati"]
    E --> E2["densite_routes"]
    E --> E3["distance_secours"]
    E --> E4["indice_equip"]
```

### Spécification détaillée

| Critère | Famille | Source | Orientation du risque | Poids AHP |
|---|---|---|---|---|
| `hand_moy` | Aléa — hydro | DEM + hydrographie | HAND faible = risque fort ; **déjà inversé** dans le CSV normalisé (`benefit` dans l'AHP) | 0,219 |
| `flux_max_log` | Aléa — hydro | DEM, accumulation D8, $\ln(1+x)$ | Direct | 0,129 |
| `twi_moy` | Aléa — hydro | DEM (pente et flux) | Direct | 0,129 |
| `distance_oued` | Aléa — oued | Hydrographie OSM | Proximité = risque fort ; `cost`, **inversé ($1-x$) au chargement dans le notebook** (`APPLIQUER_SENS = True`) | 0,129 |
| `depression_moy` | Aléa — hydro | DEM comblé − DEM brut | Direct | 0,072 |
| `ruissel_moy` | Aléa — sol | OSM landuse | Direct | 0,072 |
| `pente_moy` | Aléa — hydro | DEM | Pente faible = risque fort ; **déjà inversé** dans le CSV normalisé (`benefit` dans l'AHP) | 0,042 |
| `pct_impermeable` | Aléa — sol | Bâti + landuse + voirie | Direct | 0,042 |
| `densite_bati` | Vulnérabilité | OSM buildings | Direct | 0,071 |
| `densite_routes` | Vulnérabilité | OSM routes | Direct | 0,038 |
| `distance_secours` | Vulnérabilité | Réseau routier OSM (Dijkstra) | Direct | 0,038 |
| `indice_equip` | Vulnérabilité | OSM POI | Direct | 0,020 |

**Contrôle du sens des critères :** une cellule du notebook vérifie que, après orientation, la corrélation de Spearman de chaque variable avec le score AHP est positive. Aucune alerte n'est levée (valeurs de 0,011 pour `densite_routes` à 0,783 pour `twi_moy`). Les corrélations de `densite_bati`, `densite_routes`, `indice_equip` et `pct_impermeable` avec le score sont faibles (≤ 0,10 environ).

**Répartition des poids :** l'aléa pèse environ 83 % (somme de 0,834) et la vulnérabilité environ 17 % (0,167). Le score AHP est donc surtout un score d'aléa. Le notebook cartographie séparément `score_alea` et `score_vulnerabilite`. Par priorité GMM, la vulnérabilité moyenne reste faible partout (0,066 à 0,091) alors que l'aléa décroît de 0,491 (P1) à 0,392 (P4) : les priorités reflètent essentiellement l'aléa.

| Priorité GMM | Aléa moyen | Vulnérabilité moyenne |
|---|---|---|
| P1 | 0,491 | 0,091 |
| P2 | 0,469 | 0,080 |
| P3 | 0,400 | 0,066 |
| P4 | 0,392 | 0,089 |

**Contexte spatial :** il n'entre dans le modèle que par des variables dérivées (distances, accumulation de flux). Chaque maille est classée indépendamment de ses voisines ; les coordonnées des centroïdes servent au découpage train/test, au rattachement aux communes et aux cartes.

---

## 4. Constitution du jeu d'entraînement et de test

Aucun modèle pré-entraîné n'est réutilisé : K-Means et GMM sont entraînés de zéro, il n'y a donc pas de fine-tuning.

1. **Découpage spatial par blocs de 5 km** (905 blocs). Un tirage aléatoire de maille à maille placerait des voisines quasi identiques dans le train et le test et gonflerait les scores par autocorrélation spatiale. Avec une graine fixe ($42$), 20 % des blocs (181) forment le test : **1 597 429 mailles en entraînement, 423 276 en test (20,9 %)**.
2. **Choix de $k$ et de la covariance** : uniquement dans le train, par validation croisée à 3 plis par blocs (`GroupKFold`). Chaque ajustement du GMM utilise un sous-échantillon aléatoire de 30 000 mailles d'entraînement ; la validation se fait sur le pli de validation complet.
3. **Entraînement final** de K-Means et GMM sur le train seul (1 597 429 mailles).
4. **Évaluation** sur le test seul. La silhouette est calculée sur un échantillon de 20 000 mailles de test ; Davies-Bouldin et Calinski-Harabasz sur tout le test.
5. **Prédiction sur toutes les mailles** (train et test) uniquement pour les cartes et l'agrégation par commune, jamais pour l'évaluation.

### Choix de $k = 4$

* $k$ testés : 2 à 10 ; candidats : 3 à 8.
* Filtres d'admissibilité : stabilité ARI ≥ 0,70 entre deux ajustements indépendants, et plus petit cluster ≥ 1 % des mailles. **Seuls $k = 4$ et $k = 5$ passent** : $k = 3$ et $k = 6$ à $8$ ont une ARI entre 0,57 et 0,65.
* Trois critères en coude (ICL, log-vraisemblance en validation, variance AHP expliquée $\eta^2$) votent tous pour 4, avec une ARI de 0,863 et un plus petit cluster de 3,6 %.
* **Point d'attention :** il ne reste que deux candidats admissibles, et la fonction de coude renvoie par construction la plus petite valeur quand elle a moins de trois points. Le vote unanime pour 4 est donc un effet du filtre, pas une détection d'un vrai coude. Les valeurs brutes vont d'ailleurs dans le sens de $k = 5$ (ICL plus bas, log-vraisemblance plus haute, $\eta^2$ de 0,59 contre 0,33). $k = 4$ est conservé comme valeur plus parcimonieuse et plus stable à l'échelle de la priorisation, et `K_MANUEL` permet de l'imposer ou de le changer. Un repli automatique force $k = 4$ si le $k$ automatique avait une ARI inférieure à 0,70.
* **Covariance :** quatre formes sont comparées (*full*, *tied*, *diag*, *spherical*) sur les mêmes plis, au BIC le plus bas : **full** (BIC moyen −1,98 × 10⁶ contre −1,94 × 10⁶ pour *diag*).

---

## 5. Protocole d'évaluation et résultats

### 5.1 Évaluation sur le jeu de test

| Modèle | Accuracy | Précision macro | Rappel macro | F1 macro | RMSE score | Silhouette | Davies-Bouldin | Calinski-Harabasz |
|---|---|---|---|---|---|---|---|---|
| Référence naïve (classe majoritaire) | 0,7653 | 0,1913 | 0,2500 | 0,2168 | 0,0515 | — | — | — |
| K-Means (baseline) | 0,7653 | 0,1913 | 0,2500 | 0,2168 | **0,0350** | **0,2641** | **1,2068** | **143 835,9** |
| **GMM (modèle)** | 0,7653 | 0,1913 | 0,2500 | 0,2168 | 0,0439 | 0,2296 | 1,5931 | 66 163,9 |

Pour les métriques supervisées, chaque cluster reçoit la classe AHP (regroupée en 4 classes) la plus fréquente dans le **train**, puis cette correspondance est appliquée au test. Le GMM a de plus un BIC de −1,058 × 10⁸ (sur le train) et une log-vraisemblance moyenne de 33,19 sur le test.

### 5.2 Lecture des résultats

* **Les métriques supervisées ne distinguent pas les modèles.** Les trois lignes sont identiques (accuracy 0,765, F1 macro 0,217) : la classe AHP majoritaire pèse 76,5 % des mailles, et dans chaque cluster elle reste la classe la plus fréquente. Les deux modèles prédisent donc toujours la même classe que la référence naïve. Avec $k = 4$ clusters contre 5 classes AHP, ces métriques sont plafonnées (c'est aussi la mise en garde du notebook) : le RMSE et $\eta^2$ sont plus informatifs.
* **K-Means est meilleur sur le RMSE du score** (0,0350 contre 0,0439 pour le GMM et 0,0515 pour la référence naïve), ce qui montre que les deux partitions apportent de l'information sur le score AHP par rapport à la référence naïve.
* **K-Means est aussi meilleur sur les métriques internes** (silhouette, Davies-Bouldin, Calinski-Harabasz), ce qui est attendu : ces métriques favorisent des clusters compacts et convexes, ce que K-Means optimise. Le GMM produit des clusters qui se chevauchent.
* **Le GMM reste le modèle principal par conception**, pour ses probabilités d'appartenance et ses clusters de formes et de tailles différentes, pas parce qu'il gagnerait sur les métriques de ce test.
* **Les cibles initiales ne sont pas atteintes** : silhouette > 0,40 et Davies-Bouldin < 1,0 ne le sont par aucun des deux modèles. Des silhouettes de 0,23 à 0,26 indiquent un continuum de risque plutôt que des groupes nets.
* Le BIC du GMM sert d'indicateur de qualité d'ajustement mais pas de critère unique pour $k$.

### 5.3 Limites

* **Référence non indépendante :** la classe AHP est construite avec les mêmes critères et les mêmes poids que les features. Les métriques supervisées mesurent l'accord avec l'AHP, pas la capacité à retrouver des inondations réelles.
* **Métriques supervisées non discriminantes** à $k = 4$ (section 5.2).
* **Ordre P3 / P4 fragile :** les scores AHP moyens des clusters P3 (0,345) et P4 (0,342) sont presque égaux ; leur ordre peut changer avec la graine ou le jeu de données.
* **Choix de $k$ :** soutenu par la stabilité mais pas par un coude net (section 4) ; $k = 5$ reste une alternative défendable.
* **Poids experts :** ils ne sont pas appris ; leur sensibilité (variation de ±20 %) n'est pas testée.
* **Pas d'intervalle de confiance :** l'autocorrélation spatiale réduit fortement l'échantillon effectif des 423 276 mailles de test.
* **Normalisation min-max** faite en amont sur toutes les mailles, donc une très légère fuite d'information entre train et test.
* **Pondération par $\sqrt{w}$ :** elle agit sur les distances de K-Means ; le GMM à covariances libres y est quasi invariant, seule l'initialisation en dépend.

### 5.4 Validation métier qualitative

Une liste de 13 lieux réputés exposés (rayon de 2 km autour d'un centre approximatif) est contrôlée par la part de mailles en P1 + P2 (GMM).

| Lieu | Mailles | % P1 | % P1 + P2 | Priorité médiane |
|---|---|---|---|---|
| Aïn Sebaâ | 1 203 | 2,2 | 89,9 | 2 |
| El Jadida | 1 259 | 4,4 | 89,3 | 2 |
| Mohammedia | 1 254 | 7,7 | 82,9 | 2 |
| Berrechid | 1 258 | 5,4 | 81,9 | 2 |
| Sidi Bernoussi | 1 258 | 3,4 | 81,4 | 2 |
| Settat | 1 253 | 1,9 | 81,2 | 2 |
| Sidi Moumen | 1 266 | 7,4 | 68,8 | 2 |
| Sidi Maârouf | 1 257 | 8,3 | 58,5 | 2 |
| Aïn Chock | 1 262 | 10,1 | 58,2 | 2 |
| Bouskoura | 1 257 | 14,2 | 44,2 | 4 |
| Benslimane | 1 252 | 11,9 | 39,5 | 4 |
| Nouaceur | 1 251 | 21,8 | 37,9 | 4 |
| Lahraouyine | 1 256 | 12,1 | 14,1 | 4 |

Neuf lieux sur treize ont une part P1 + P2 supérieure à 50 %, mais Lahraouyine (14,1 %), Nouaceur, Benslimane et Bouskoura sortent nettement en dessous. Ce contrôle est qualitatif : les centres sont approximatifs et il ne remplace pas une vérité terrain.

### 5.5 Validation prévue (non réalisée dans le notebook)

* **Taux de capture :** proportion des points noirs historiques d'inondation situés dans les mailles de priorité élevée, avec un seuil visé de 75 % :
  $$TC = \frac{\text{points noirs dans les mailles P1 + P2}}{\text{nombre total de points noirs}}$$
  Cette validation exige un inventaire de points noirs géoréférencés, qui n'est pas exploité dans le notebook actuel (`Validation.valider()` reste à faire).
* **Stabilité d'échelle (MAUP) :** comparaison avec une grille de 50 m.

---

## 6. Agrégation par commune (aide à la décision)

Les mailles sont rattachées à leur commune par leur centroïde (153 communes, aucune maille sans commune ; la surface couverte par les mailles représente environ 100 % de la surface de chaque commune, ce qui sert de contrôle). Pour chaque commune :

* `pct_zones_elevees` : part de mailles de priorité ≤ 2 (P1 + P2) ;
* `score_moyen`, `score_max` : statistiques du score AHP ;
* `cluster_dominant_id` : cluster GMM le plus fréquent dans la commune ;
* `indice_priorite` : combinaison pondérée de composantes normalisées (min-max), avec les poids nominaux 0,45 (`pct_zones_elevees`), 0,35 (`score_moyen`) et 0,20 (bâti exposé). Le bâti exposé n'est pas renseigné dans ce notebook (`COL_BATI_M2 = None`), donc les poids effectifs sont 0,562 et 0,437 ; il est calculé à part dans le notebook de généralisation et d'agrégation (`06`) ;
* `rang_priorite` et recommandation : « très prioritaire » (10 % des meilleurs rangs), « prioritaire » (jusqu'à 30 %), « suivi » (le reste), accompagnée de l'intervention type du cluster dominant.

**Résultats :** El Jadida (indice 0,94 ; 82,3 % de zones élevées), Mohammedia (0,75 ; 71,8 %) et Berrechid (0,69 ; 57,5 %) ouvrent le classement. La priorité du cluster dominant donne : P1 = 0 commune, P2 = 10, P3 = 30, P4 = 113.

---

## 7. Traçabilité et intégration en base (PostGIS)

Les résultats sont enregistrés dans la base `geoai_casablanca`, avec le même CRS (EPSG:26191) :

| Table | Contenu |
|---|---|
| `couche_inondation_derivee_mailles` | Couche d'analyse dérivée : 117 391 carrés de 100 m de la fenêtre de Casablanca (`BBOX_CASA` : X 275 000–320 000, Y 312 000–350 000), avec cluster, priorité, libellé, score et probabilité des deux modèles. Géométrie `POLYGON`, SRID 26191, clé primaire `maille_id`, index spatial GiST. |
| `clustering_metadonnees_tracabilite` | Une ligne par modèle (2 lignes) : type, rôle, nombre de clusters, covariance, graine, taille des blocs, part de test, nombre de mailles train/test, date d'entraînement, date de traitement et métriques obtenues sur le test. Clé primaire `(calcul_id, id)`. |

La couche est reliée à la table de métadonnées par la clé étrangère `(calcul_id, modele_retenu_id) → (calcul_id, id)`, de sorte que chaque maille est rattachée au modèle, à la date et aux métriques qui l'ont produite. Les contrôles finaux vérifient le SRID, l'absence de géométrie invalide et que chacune des 117 391 mailles est reliée à son modèle.

**Fichiers produits** (dossier `donnees_traitees/clustering`) : `modele_clustering.csv`, `cluster_typologie.csv`, `affectation_cluster.csv`, `evaluation_test.csv`, `commune.csv`, `priorite_commune.csv`, `commune.gpkg`, `priorite_commune.gpkg`, `resultats_mailles_casablanca.csv` et `.gpkg`, `documentation_modeles.json`, ainsi que les figures (`choix_k.png`, `matrices_confusion.png`, `carte_clusters.png`, `carte_alea_vulnerabilite.png`, `carte_classes_commune.png`, `carte_casablanca.png`).

---

## 8. Résumé

Typologie non supervisée du risque d'inondation sur grille de 100 m, à partir de 12 attributs topo-hydrologiques, de surface et d'exposition pondérés par un AHP. Le modèle principal (GMM, $k = 4$, covariance *full*) est comparé à une baseline K-Means sur un jeu de test spatialement séparé : les métriques de classification sont identiques à la référence naïve (accuracy 0,765, F1 macro 0,217), K-Means est meilleur sur le RMSE du score (0,035 contre 0,044) et sur les métriques internes, et le GMM apporte la probabilité d'appartenance. Les clusters sont ordonnés en priorités P1 à P4 puis agrégés par commune (153 communes, El Jadida, Mohammedia et Berrechid en tête). Le résultat mesure la cohérence avec la référence AHP ; la validation sur des inondations observées reste à faire.
