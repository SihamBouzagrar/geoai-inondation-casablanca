# Note de recommandations — Risque d'inondation, région Casablanca-Settat

*Note générée automatiquement par `scripts/06_recommandations.py` le 09/12/2026 à 11:51. Ne pas la modifier à la main : relancer le script.*

**Phase 6 — Question 4.** Base `geoai_casablanca`, CRS EPSG:26191. Modèle : GMM (id 2, k = 5, entraîné le 2026-11-19), scénario AHP « base » (calcul du 2026-11-19).

## 1. Synthèse

| Rang | Recommandation | Pour qui | Indicateur | Horizon |
|---|---|---|---|---|
| 1 | **R1** — Prépositionner des moyens d'intervention dans les poches bâties exposées éloignées des secours | Protection Civile, autorités locales | 5 519 194 m² | Immédiat |
| 2 | **R2** — Mettre en sûreté les établissements sensibles situés en zone à risque élevé | Protection Civile, délégations Santé et Éducation, communes | 52 établissements | Court terme |
| 3 | **R3** — Engager un plan d'action inondation dans les communes très prioritaires | Communes, Agence Urbaine de Casablanca, Wilaya | 15 communes | Court terme |
| 4 | **R4** — Surveiller et drainer les tronçons du réseau routier principal exposés | Gestionnaires de voirie, Casa Transports, Protection Civile | 115,7 km | Moyen terme |
| 5 | **R5** — Encadrer l'urbanisation des zones à risque élevé non bâties au contact de l'urbain | Agence Urbaine de Casablanca, communes | 4 423 ha | Long terme |

## 2. Méthode commune

Une maille de 100 m est dite **à risque élevé** quand deux résultats concordent : sa classe AHP est au moins 4 (sur 5) **et** son cluster GMM est de priorité 2 ou moins. Exiger l'accord des deux évite de s'appuyer sur un seul modèle. Cela représente 141 921 mailles sur 2 020 705 (7,0 %), dont 5 367 contiennent du bâti OSM.

**Règle de priorisation des recommandations :** (1) la sécurité des personnes passe avant celle des biens, (2) l'action la plus urgente passe avant l'action de long terme, (3) à niveau égal, l'enjeu mesuré le plus important passe en premier. À l'intérieur de chaque recommandation, les éléments sont classés (`rang_local`) : poches par bâti exposé, établissements par type puis score, communes par indice de priorité, tronçons par longueur exposée pondérée par le type de voie (autoroute ×4, voie express ×3, primaire ×2, secondaire ×1), zones par surface.

Paramètres utilisés (table `param_recommandation`, modifiables puis rejouables) :

| Paramètre | Valeur | Rôle |
|---|---|---|
| `classe_ahp_min` | 4 | Classe AHP minimale d'une maille à risque élevé |
| `priorite_gmm_max` | 2 | Priorité GMM maximale d'une maille à risque élevé |
| `seuil_secours_m` | 3 000 | Distance au secours au-delà de laquelle une zone est mal desservie (R1, R2) |
| `dbscan_eps_m` / `dbscan_min_mailles` | 250 / 5 | Regroupement des mailles bâties en poches (R1) |
| `r4_longueur_min_m` | 200 | Longueur exposée minimale d'un tronçon (R4) |
| `r5_distance_bati_m` / `r5_surface_min_ha` | 500 / 5 | Définition du front d'urbanisation (R5) |

## 3. Recommandations détaillées

### R1 — Prépositionner des moyens d'intervention dans les poches bâties exposées éloignées des secours

**Priorité 1 · Immédiat · pour : Protection Civile, autorités locales**

**Action.** Vérifier avec la Protection Civile l'implantation réelle de ses unités autour de chaque poche ; là où aucune unité n'est à moins de 3 km, installer avant la saison des pluies un dépôt de motopompes et de matériel d'évacuation au site proposé, en commençant par les poches au plus fort bâti exposé.

**Justification par les données.** Le bâti OSM situé en zone à risque élevé couvre 15 660 661 m² (39,2 % du bâti de la région) ; 7 574 446 m² se trouvent à plus de 3 km d'un point de secours. Les 15 plus grandes poches regroupent 5 519 194 m² de bâti exposé sur 1 746 ha, à 22,0 km en moyenne du point de secours le plus proche. La base ne compte que 50 points de secours (police, gendarmerie, pompiers) pour toute la région.

**Seuil de déclenchement.** Poche d'au moins 5 mailles bâties à risque élevé, à plus de 3 km d'un point de secours.

**Poches retenues (classées par bâti exposé)** (extrait ; liste complète dans la couche `reco_zone + reco_point` de la webmap) :

| Rang | Poche | Surface (ha) | Bâti exposé (m²) | Score AHP moyen | Distance au secours (km) |
|---|---|---|---|---|---|
| 1 | Poche 1 — Berrechid برشيد | 771 | 2 399 575 | 0,491 | 22,3 |
| 2 | Poche 2 — El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة | 462 | 1 408 855 | 0,485 | 30,2 |
| 3 | Poche 3 — Nouaceur ⵏⵡⴰⵚⵕ النواصر | 83 | 281 660 | 0,489 | 12,1 |
| 4 | Poche 4 — El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة | 74 | 172 583 | 0,486 | 31,1 |
| 5 | Poche 5 — Nouaceur ⵏⵡⴰⵚⵕ النواصر | 54 | 155 945 | 0,486 | 12,7 |
| 6 | Poche 6 — Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 30 | 138 677 | 0,510 | 3,4 |
| 7 | Poche 7 — Aïn Harrouda عين حرودة | 23 | 138 231 | 0,497 | 6,2 |
| 8 | Poche 8 — Mohammédia المحمدية | 31 | 132 619 | 0,474 | 4,9 |
| 9 | Poche 9 — Sidi Hajjaj Oued Hassar ⵙⵉⴷⵉ ⵃⵊⵊⴰⵊ ⵡⴰⴷ ⵃⵚⵚⵕ سيدي حجاج واد | 52 | 126 240 | 0,503 | 9,3 |
| 10 | Poche 10 — Nouaceur ⵏⵡⴰⵚⵕ النواصر | 36 | 126 099 | 0,481 | 12,5 |

**Limites.** Distance euclidienne aux points de secours OSM (50 points, dont 4 casernes) : la couverture réelle de la Protection Civile est sous-représentée dans OSM.

### R2 — Mettre en sûreté les établissements sensibles situés en zone à risque élevé

**Priorité 2 · Court terme · pour : Protection Civile, délégations Santé et Éducation, communes**

**Action.** Pour chaque équipement listé : plan de mise en sûreté et d'évacuation, vérification des accès et des sous-sols, consigne de fermeture préventive en cas d'alerte orange.

**Justification par les données.** 52 établissements sensibles sont situés dans une maille à risque élevé (21 school, 12 clinic, 6 college, 3 hospital, 3 sports_centre, 2 community_centre, 1 kindergarten, 1 nursing_home, 1 shelter, 1 town_hall, 1 university), dont 10 à plus de 3 km d'un point de secours. S'y ajoutent 345 pharmacies, non listées une à une mais utiles pour l'alerte de proximité.

**Seuil de déclenchement.** Établissement de soins, d'enseignement, d'accueil ou de gestion de crise situé dans une maille de classe AHP >= 4 et de priorité GMM <= 2.

**Établissements à traiter en premier** (extrait ; liste complète dans la couche `reco_point` de la webmap) :

| Rang | Établissement | Type OSM | Commune | Score AHP | Distance au secours (km) |
|---|---|---|---|---|---|
| 1 | Clinique Mazagan | hospital | El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة | 0,507 | 32,9 |
| 2 | Azzouzi صيدلية العزوزي | hospital | Settat ⵥⵟⵟⴰⵟ سطات | 0,451 | 0,3 |
| 3 | Kiné oum & co | hospital | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,444 | 3,0 |
| 4 | clinique anfa | clinic | Mohammédia المحمدية | 0,555 | 1,2 |
| 5 | أمراض القلب | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,521 | 1,4 |
| 6 | Laboratore de Biologie Medicale Casa Analyses | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,505 | 0,8 |
| 7 | clinique ain saba3 | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,504 | 1,0 |
| 8 | Clinique Maghreb مصحة المغرب | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,487 | 1,0 |
| 9 | clinique firdaous | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,478 | 1,0 |
| 10 | Clinique Abdelmoumen | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,476 | 0,0 |
| 11 | Hôpital Privé de Casablanca Aîn Sebaâ | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,454 | 1,4 |
| 12 | clinique Elmouahidin | clinic | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 0,448 | 2,0 |
| 13 | Clinique Assalam | clinic | Settat ⵥⵟⵟⴰⵟ سطات | 0,447 | 0,3 |
| 14 | Clinic (sans nom OSM) | clinic | Oulad Salah ⵡⵍⴰⴷ ⵚⴰⵍⵃ أولاد صالح | 0,446 | 3,5 |
| 15 | Clinic (sans nom OSM) | clinic | Settat ⵥⵟⵟⴰⵟ سطات | 0,446 | 1,6 |

**Limites.** Inventaire OSM incomplet et types OSM non vérifiés (une pharmacie peut être étiquetée « hospital ») : relecture de la liste avant diffusion. La position d'un point ne dit rien de la hauteur du plancher.

### R3 — Engager un plan d'action inondation dans les communes très prioritaires

**Priorité 3 · Court terme · pour : Communes, Agence Urbaine de Casablanca, Wilaya**

**Action.** Lancer un diagnostic d'assainissement pluvial et un plan d'action communal, avec l'intervention type du cluster dominant de chaque commune.

**Justification par les données.** 15 communes sur 153 sont « très prioritaires » ; leur part de mailles en priorité GMM 1–2 va de 22,8 à 80,4 %. Elles regroupent 21 152 ha à risque élevé, 11 651 719 m² de bâti exposé et environ 757 999 habitants dans ces zones (RGPH 2024, densité supposée uniforme). En tête : El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة, Berrechid برشيد, Mohammédia المحمدية.

**Seuil de déclenchement.** Commune classée « très prioritaire » par l'indice de priorité communal de la phase 4 (10 % des meilleurs rangs).

**Communes très prioritaires** (extrait ; liste complète dans la couche `reco_zone` de la webmap) :

| Rang | Commune | Zones P1–P2 (%) | Risque élevé (ha) | Bâti exposé (m²) | Habitants estimés | Intervention type |
|---|---|---|---|---|---|---|
| 1 | El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة | 80,4 | 1 248 | 1 676 112 | 99 088 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 2 | Berrechid برشيد | 58,4 | 1 220 | 2 450 880 | 68 149 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 3 | Mohammédia المحمدية | 69,2 | 549 | 436 663 | 30 493 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 4 | Médiouna مديونة | 59,0 | 99 | 34 278 | 6 741 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 5 | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 63,9 | 3 234 | 6 961 299 | 481 407 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 6 | Had Soualem حـد الـسـوالـم | 55,9 | 375 | 25 336 | 14 621 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 7 | Azemmour أزمور | 62,5 | 38 | 3 150 | 3 602 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 8 | Deroua ⴷⵔⵡⴰ الدروة | 53,7 | 242 | 6 534 | 16 999 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 9 | Lahraouyine الهراويين | 54,7 | 244 | 56 989 | 13 048 | Protection des berges et zones tampons le long des oueds |
| 10 | El Borouj ⵍⴱⵕⵓⵊ البروج | 47,2 | 287 | 0 | 4 928 | Protection des berges et zones tampons le long des oueds |
| 11 | Ouled Ghanem أولاد غانم | 33,7 | 6 423 | 304 | 8 057 | Protection des berges et zones tampons le long des oueds |
| 12 | Méchouar de Casablanca ⵍⵎⵉⵛⵡⴰⵔ ⵏ ⵜⴳⵎⵉ ⵜⵓⵎⵍⵉⵍⵜ مشور الد | 63,6 | 0 | 0 | 0 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 13 | Bir Jdid ⴱⵉⵔ ⵊⴷⵉⴷ البير الجديد | 51,5 | 63 | 174 | 3 262 | Gestion des eaux pluviales : désimperméabilisation, noues, revêtements perméables |
| 14 | Sidi M'Hamed Akhdim سيدي امحمد اخديم | 32,2 | 3 610 | 0 | 2 866 | Protection des berges et zones tampons le long des oueds |
| 15 | Loualidia ⵍⵡⴰⵍⵉⴷⵢⵢⴰ الوليدية | 22,8 | 3 520 | 0 | 4 738 | Protection des berges et zones tampons le long des oueds |

**Limites.** Indice communal calculé sans le bâti exposé (non renseigné en phase 4) ; population estimée à densité uniforme.

### R4 — Surveiller et drainer les tronçons du réseau routier principal exposés

**Priorité 4 · Moyen terme · pour : Gestionnaires de voirie, Casa Transports, Protection Civile**

**Action.** Curage des avaloirs avant l'hiver, signalisation de coupure et itinéraires de délestage pour les tronçons listés ; les intégrer au calcul des itinéraires d'intervention.

**Justification par les données.** 250 tronçons du réseau principal traversent des mailles à risque élevé sur au moins 200 m chacun, soit 115,7 km exposés (9,4 % des 1 234 km de réseau principal de la base). Par type de voie : primary 45,8 km, secondary 37,4 km, trunk 25,5 km, motorway 7,1 km.

**Seuil de déclenchement.** Tronçon du réseau principal traversant au moins 200 m de mailles à risque élevé.

**Tronçons les plus exposés** (extrait ; liste complète dans la couche `reco_ligne` de la webmap) :

| Rang | Voie | Type | Commune | Longueur exposée (m) | Score AHP moyen |
|---|---|---|---|---|---|
| 1 | Axe non nommé | secondary | Ouled Zidane أولاد زيدان | 5 679 | 0,486 |
| 2 | Autoroute Rabat - Safi الطريق السيار الرباط - آسفي | motorway | Lahraouyine الهراويين | 1 117 | 0,486 |
| 3 | Autoroute Tit Mellil - Berrechid الطريق السيار تيط مليل - برشيد | motorway | El Majjatia Ouled Taleb المجاطية أولاد طالب | 1 082 | 0,472 |
| 4 | Autoroute Urbaine de Casablanca الطريق السيار الحضري للدار البيضاء | trunk | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 1 425 | 0,489 |
| 5 | Autoroute Tit Mellil - Berrechid الطريق السيار تيط مليل - برشيد | motorway | El Majjatia Ouled Taleb المجاطية أولاد طالب | 1 024 | 0,475 |
| 6 | Boulevard Moulay Ismail شارع مولاي إسماعيل | primary | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 1 911 | 0,497 |
| 7 | Autoroute Rabat - Safi الطريق السيار الرباط - آسفي | motorway | Lahraouyine الهراويين | 938 | 0,483 |
| 8 | Boulevard Moulay Ismail شارع مولاي إسماعيل | primary | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 1 855 | 0,499 |
| 9 | Autoroute Urbaine de Casablanca الطريق السيار الحضري للدار البيضاء | trunk | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 1 234 | 0,488 |
| 10 | Axe non nommé | trunk | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 1 059 | 0,507 |
| 11 | Autoroute Tit Mellil - Berrechid الطريق السيار تيط مليل - برشيد | motorway | Lahraouyine الهراويين | 738 | 0,491 |
| 12 | Axe non nommé | trunk | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 923 | 0,507 |
| 13 | Autoroute Urbaine de Casablanca الطريق السيار الحضري للدار البيضاء | trunk | Casablanca ⵜⴰⴷⴷⴰⵔⵜ ⵜⵓⵎⵍⵉⵍⵜ الدار البيضاء | 884 | 0,493 |
| 14 | Axe non nommé | trunk | Oulad Azzouz ⵡⵍⴰⴷ ⵄⵣⵣⵓⵣ أولاد عزوز | 880 | 0,476 |
| 15 | Route de Mohammédia | trunk | Aïn Harrouda عين حرودة | 808 | 0,472 |

**Limites.** Seul le réseau principal (autoroute à secondaire) est dans la base ; résolution 100 m : un tronçon est exposé s'il traverse une maille à risque, sans hauteur d'eau.

### R5 — Encadrer l'urbanisation des zones à risque élevé non bâties au contact de l'urbain

**Priorité 5 · Long terme · pour : Agence Urbaine de Casablanca, communes**

**Action.** Inscrire ces zones dans les documents d'urbanisme (constructibilité conditionnée ou réservation pour bassins de rétention) avant qu'elles ne s'urbanisent.

**Justification par les données.** 360 zones non bâties à risque élevé touchent le front urbain (moins de 500 m du bâti), pour 4 423 ha au total. Les plus étendues sont à El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة (235 ha), Moulay Abdellah ⵎⵓⵍⴰⵢ ⵄⴱⴷⵍⵍⴰ ⴰⵎⵖⴰⵕ مولاي عبد الله (89 ha), Lgharbia الإثنين الغربية (86 ha). Les urbaniser ajouterait des enjeux là où l'aléa est déjà le plus fort.

**Seuil de déclenchement.** Zone d'au moins 5 ha, non bâtie, à risque élevé, à moins de 500 m d'une maille bâtie.

**Zones les plus étendues** (extrait ; liste complète dans la couche `reco_zone` de la webmap) :

| Rang | Zone | Surface (ha) | Score AHP moyen |
|---|---|---|---|
| 1 | Zone à encadrer — El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة | 235 | 0,480 |
| 2 | Zone à encadrer — Moulay Abdellah ⵎⵓⵍⴰⵢ ⵄⴱⴷⵍⵍⴰ ⴰⵎⵖⴰⵕ مولاي عبد الله | 89 | 0,474 |
| 3 | Zone à encadrer — Lgharbia الإثنين الغربية | 86 | 0,484 |
| 4 | Zone à encadrer — Had Soualem حـد الـسـوالـم | 85 | 0,484 |
| 5 | Zone à encadrer — Lahsasna لحساسنة | 79 | 0,510 |
| 6 | Zone à encadrer — Oulad Sbaïta أولاد سبيطة | 47 | 0,488 |
| 7 | Zone à encadrer — Moulay Abdellah ⵎⵓⵍⴰⵢ ⵄⴱⴷⵍⵍⴰ ⴰⵎⵖⴰⵕ مولاي عبد الله | 46 | 0,474 |
| 8 | Zone à encadrer — Ouled Ghanem أولاد غانم | 45 | 0,495 |
| 9 | Zone à encadrer — El Jadida ⵍⵊⴰⴷⵉⴷⴰ الجديدة | 43 | 0,480 |
| 10 | Zone à encadrer — Loualidia ⵍⵡⴰⵍⵉⴷⵢⵢⴰ الوليدية | 41 | 0,521 |

**Limites.** Le bâti OSM est incomplet : une partie des zones « non bâties » peut déjà être construite.

## 4. Limites communes

- Les priorités reflètent surtout l'**aléa** : dans l'AHP, l'aléa pèse environ 83 % et la vulnérabilité 17 % (phase 4).
- La référence AHP n'est pas indépendante des features du clustering, et aucune validation sur des inondations observées (points noirs) n'a encore été faite : les recommandations désignent des zones **à vérifier en priorité**, pas des zones dont l'inondation est prouvée.
- Le bâti OSM est très incomplet (39,9 km² cartographiés pour toute la région) : les surfaces de bâti exposé sont des minimums.
- Les distances aux secours (Q2) sont des distances à vol d'oiseau vers 50 points OSM ; elles surestiment l'isolement là où des unités existent sans être cartographiées.

## 5. Intégration et reproductibilité

- Tables : `recommandation` (5 lignes), `reco_zone`, `reco_point`, `reco_ligne` (clé étrangère vers `recommandation`, EPSG:26191, index GiST).
- Vues de diffusion pour GeoServer / pg_featureserv : `pub_reco_zone`, `pub_reco_point`, `pub_reco_ligne`.
- Fichiers pour la webmap (EPSG:4326) : `donnees_traitees/recommandations/` (`reco_zones.geojson`, `reco_points.geojson`, `reco_lignes.geojson`, `recommandations.json`), affichés par `webmap/recommandations.js` (couches + panneau).
- Rejeu : `python scripts/06_recommandations.py` (recalcule tout et régénère cette note).
