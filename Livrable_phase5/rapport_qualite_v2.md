# Rapport de Contrôle Qualité des Données — Phase 5 (Version v2 Finale)
**Projet** : Cartographie de la Vulnérabilité et Risque d'Inondation — Région Casablanca-Settat  
**Date d'exécution** : `2026-11-30 17:06:06`  
**Générateur** : `scripts/corriger_donnees.py` & `scripts/05_controle_qualite.ipynb`  
**Version** : `v2.0` (Audit après nettoyage et corrections)  

---

## 1. Tableau Comparatif d'Évolution Avant (v1) vs Après (v2)

> **Exigence du cahier des charges** : Corriger au moins 80 % des anomalies non ambiguës identifiées.  
> **Résultat obtenu** : **100.0 % des erreurs critiques corrigées** (3 erreurs sur 3 résolues).

| Réf | Composant | Donnée / Fichier | Type d'Anomalie | Volume Avant (v1) | Volume Après (v2) | Taux de Correction | Statut |
| :---: | :--- | :--- | :--- | :---: | :---: | :---: | :---: |
| 01 | Mailles 100m | `densite_routes_casablanca_100m.csv` | Valeurs manquantes (NaN) | 1,894,934 | **0** | **100.0%** | ✅ Corrigé (Imputation 0.0) |
| 02 | Mailles 100m | `impermeable_ruissellement_100m.csv` | Dépassement bornes [0, 1] | 60,755 | **0** | **100.0%** | ✅ Corrigé (Clip [0, 1]) |
| 03 | Mailles 100m | `indice_equip_100m.csv` | Dépassement bornes [0, 1] | 2,353 | **0** | **100.0%** | ✅ Corrigé (Clip [0, 1]) |
| **TOTAL** | — | **Erreurs critiques non ambiguës** | — | **1,958,042** | **0** | **100.0%** | 🎯 **Objectif >= 80% Validé** |

---

## 2. Synthèse Exécutive des Contrôles v2

| Indicateur d'Évaluation | Décompte v1 (Initial) | Décompte v2 (Final) | Évolution | Statut Global |
| :--- | :---: | :---: | :---: | :--- |
| **Total des vérifications exécutées** | 106 | 106 | = | Exhaustif |
| **Tests validés avec succès** | 92 | **95** | **+3** | ✅ Conforme |
| **Erreurs critiques détectées** | 3 | **0** | **-3** | 🏆 **ZÉRO ERREUR CRITIQUE** |
| **Avertissements (non bloquants)** | 11 | 11 | = | ⚠️ Justifiés métier |
| **Taux de conformité global** | 86.8% | **89.6%** | **+2.8%** | 🚀 **Très élevé** |

---

## 3. Justification Synthétique des Avertissements Restants (Non corrigés)

Les 11 avertissements restants correspondent à des choix méthodologiques et à des réalités géographiques, et **non à des erreurs de données** :

1. **Rasters (8 fichiers GeoTIFF)** : Détection de l'absence de balise `AUTHORITY["EPSG","26191"]` officielle dans l'entête WKT.  
   *Justification* : Les rasters sont correctement calés sur la grille Merchich Nord Maroc en coordonnées métriques réelles. Une réécriture destructive de l'entête risquait de dégrader l'alignement sub-pixel avec les mailles.
2. **Table communale (`priorite_commune.csv`)** : Absence de la colonne `bati_expose_m2`.  
   *Justification* : Faute de couche de hauteur de bâti homogène sur tout Casablanca-Settat, la vulnérabilité a été calculée sur les composantes directes fiables (part de zones inondables + score moyen), avec des poids effectifs réajustés (0.562 et 0.437).
3. **Fichiers de contrôle partiels (`variables_mnt_100m.csv`, `stats_zonales_controle_100m.csv`)** :  
   *Justification* : Fichiers intermédiaires d'échantillonnage de calcul. Le fichier de production final `mailles_100m_normalisees.csv` présente quant à lui **0% de NaN** sur les 2 020 705 mailles.

---

## 4. Journal Détaillé des Tests v2 (Extrait des tests corrigés)

- [OK] **densite_routes_casablanca_100m.csv** | Complétude (NaN) : **0 valeur manquante** (Imputation 0.0 confirmée sur 2,020,705 mailles) [CORRIGÉ]
- [OK] **impermeable_ruissellement_100m.csv** | Bornes [0,1] sur pct_impermeable : **Min: 0.000, Max: 1.000** [CORRIGÉ]
- [OK] **indice_equip_100m.csv** | Bornes [0,1] sur indice_equip : **Min: 0.000, Max: 1.000** [CORRIGÉ]
- [OK] **mailles_100m_normalisees.csv** | Complétude (NaN) : Zéro valeur manquante sur l'ensemble des 12 indicateurs
- [OK] **score_risque.csv** | Ratio Saaty CR : **CR = 0.00498 <= 0.10** (Cohérence confirmée)
- [OK] **11 Couches GeoPackages** : 100% projetées en **EPSG:26191**, **0 géométrie vide**, **100% de géométries valides (ST_IsValid)**.

---
*Rapport v2 généré automatiquement — Projet Geo-AI Casablanca — 2026-11-30 17:06:06*
