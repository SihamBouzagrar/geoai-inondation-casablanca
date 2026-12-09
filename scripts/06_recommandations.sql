-- =============================================================================
-- 06_recommandations.sql
-- Question 4 : couche de recommandations priorisées pour les décideurs
-- Base : geoai_casablanca | CRS : EPSG:26191
--
-- Prérequis (dans cet ordre) :
--   Livrable_phase3 (schéma + import), phase 4 (AHP, clustering),
--   06_enrichissement_Q2.py (commune_id, zone_secours, distance_secours_m),
--   06_generalisation_agregation.sql (Q1).
--
-- Exécution :
--   psql -h localhost -U postgres -d geoai_casablanca -v ON_ERROR_STOP=1 -f scripts/06_recommandations.sql
--   (ou via scripts/06_recommandations.py, qui exporte aussi le GeoJSON et la note)
--
-- Rejouable : chaque exécution vide et recalcule les tables reco_*.
-- Aucune valeur n'est écrite à la main : tous les chiffres des justifications
-- sont calculés à partir de la base au moment de l'exécution.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0. Paramètres (modifiables, documentés dans la note de recommandations)
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS param_recommandation;
CREATE TABLE param_recommandation AS
SELECT
    (SELECT MAX(id) FROM calcul_ahp)                         AS calcul_id,
    -- modèle principal = GMM (role 'modele'), le plus récent pour ce calcul AHP
    (SELECT id FROM modele_clustering
      WHERE role = 'modele'
        AND calcul_id = (SELECT MAX(id) FROM calcul_ahp)
      ORDER BY date_entrainement DESC, id DESC LIMIT 1)      AS modele_id,
    4::smallint     AS classe_ahp_min,        -- classes AHP 4 (élevé) et 5 (très élevé)
    2::smallint     AS priorite_gmm_max,      -- clusters GMM de priorité 1 et 2
    3000::numeric   AS seuil_secours_m,       -- au-delà : desserte moyenne ou sous-desservi
    250::numeric    AS dbscan_eps_m,          -- regroupement des poches bâties (R1)
    5::int          AS dbscan_min_mailles,
    15::int         AS r1_nb_poches,          -- nombre de poches retenues
    500::numeric    AS r5_distance_bati_m,    -- front d'urbanisation (R5)
    5::numeric      AS r5_surface_min_ha,
    200::numeric    AS r4_longueur_min_m,     -- tronçon routier exposé minimal (R4)
    -- établissements qui accueillent des personnes vulnérables ou servent à la
    -- gestion de crise ; l'ordre du tableau donne l'ordre de traitement (R2)
    ARRAY['hospital','clinic','nursing_home','school','kindergarten','college',
          'university','town_hall','community_centre','shelter','sports_centre',
          'stadium']::text[]
                    AS fclass_sensibles;

-- Formatage des nombres à la française (indépendant de la locale du serveur)
DROP FUNCTION IF EXISTS reco_fmt(double precision, int);
CREATE FUNCTION reco_fmt(x double precision, decimales int DEFAULT 0)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT translate(
        to_char(ROUND(x::numeric, decimales),
                CASE WHEN decimales = 0 THEN 'FM999,999,999,990'
                     ELSE 'FM999,999,999,990.' || repeat('0', decimales) END),
        ',.', ' ,')
$$;

-- -----------------------------------------------------------------------------
-- 1. Structures (créées une fois, vidées à chaque exécution)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS recommandation (
    id                   SERIAL PRIMARY KEY,
    code                 VARCHAR(4)  NOT NULL UNIQUE,      -- R1 … R5
    rang                 SMALLINT    NOT NULL UNIQUE CHECK (rang BETWEEN 1 AND 5),
    titre                TEXT        NOT NULL,
    utilisateurs_cibles  TEXT        NOT NULL,
    action               TEXT        NOT NULL,
    justification        TEXT        NOT NULL,
    indicateur           TEXT        NOT NULL,
    valeur_indicateur    NUMERIC,
    unite                VARCHAR(20),
    seuil_declenchement  TEXT,
    horizon              VARCHAR(20) CHECK (horizon IN ('Immédiat','Court terme','Moyen terme','Long terme')),
    couche               VARCHAR(40),                        -- couche webmap associée
    limites              TEXT,
    calcul_id            INTEGER REFERENCES calcul_ahp(id),
    modele_id            INTEGER REFERENCES modele_clustering(id),
    date_generation      TIMESTAMPTZ NOT NULL DEFAULT now()
);
COMMENT ON TABLE recommandation IS
    'Q4 — Recommandations priorisées (rang 1 = la plus urgente), justifiées par les données du projet.';

CREATE TABLE IF NOT EXISTS reco_zone (
    id                 SERIAL PRIMARY KEY,
    recommandation_id  INTEGER NOT NULL REFERENCES recommandation(id) ON DELETE CASCADE,
    rang_local         INTEGER,
    commune_id         INTEGER REFERENCES commune(id),
    libelle            TEXT,
    nb_mailles         INTEGER,
    surface_ha         NUMERIC,
    bati_expose_m2     NUMERIC,
    population_est     NUMERIC,
    score_moyen        NUMERIC,
    distance_secours_m NUMERIC,
    detail             JSONB,
    geom               GEOMETRY(MULTIPOLYGON, 26191) NOT NULL,
    CONSTRAINT reco_zone_geom_valid CHECK (ST_IsValid(geom))
);

CREATE TABLE IF NOT EXISTS reco_point (
    id                 SERIAL PRIMARY KEY,
    recommandation_id  INTEGER NOT NULL REFERENCES recommandation(id) ON DELETE CASCADE,
    rang_local         INTEGER,
    commune_id         INTEGER REFERENCES commune(id),
    nom                TEXT,
    categorie          VARCHAR(80),
    fclass             VARCHAR(80),
    score_ahp          NUMERIC,
    distance_secours_m NUMERIC,
    detail             JSONB,
    geom               GEOMETRY(POINT, 26191) NOT NULL
);

CREATE TABLE IF NOT EXISTS reco_ligne (
    id                 SERIAL PRIMARY KEY,
    recommandation_id  INTEGER NOT NULL REFERENCES recommandation(id) ON DELETE CASCADE,
    rang_local         INTEGER,
    commune_id         INTEGER REFERENCES commune(id),
    route_fid          INTEGER REFERENCES route(fid),
    nom_rue            TEXT,
    type_voie          VARCHAR(80),
    longueur_exposee_m NUMERIC,
    score_moyen        NUMERIC,
    geom               GEOMETRY(MULTILINESTRING, 26191) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_reco_zone_geom   ON reco_zone  USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_reco_point_geom  ON reco_point USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_reco_ligne_geom  ON reco_ligne USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_maille_geom      ON maille     USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_affect_maille    ON affectation_cluster (maille_id, modele_id);
CREATE INDEX IF NOT EXISTS idx_score_maille     ON score_risque (maille_id, calcul_id);

-- Remise à zéro (les reco_* suivent par ON DELETE CASCADE)
DELETE FROM recommandation;

-- -----------------------------------------------------------------------------
-- 2. Table de travail : mailles à risque élevé (accord AHP + GMM)
--    Une maille est « à risque élevé » si sa classe AHP est >= 4 ET si son
--    cluster GMM est de priorité 1 ou 2. Exiger l'accord des deux évite de
--    s'appuyer sur un seul modèle (voir limites de la phase 4).
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS reco_maille_risque;
CREATE TABLE reco_maille_risque AS
SELECT m.id, m.geom, m.centroide, m.commune_id,
       COALESCE(m.densite_bati, 0)           AS densite_bati,
       COALESCE(m.densite_bati, 0) * 10000.0 AS bati_m2,
       m.distance_secours_m, m.secours_proche_nom, m.niveau_desserte,
       s.valeur AS score_ahp, s.classe, ct.priorite AS priorite_gmm,
       a.probabilite AS proba_gmm
FROM maille m
JOIN param_recommandation p ON TRUE
JOIN score_risque s        ON s.maille_id = m.id AND s.calcul_id = p.calcul_id
JOIN affectation_cluster a ON a.maille_id = m.id AND a.modele_id = p.modele_id
JOIN cluster_typologie ct  ON ct.id = a.cluster_id
WHERE s.classe >= p.classe_ahp_min
  AND ct.priorite <= p.priorite_gmm_max;

ALTER TABLE reco_maille_risque ADD PRIMARY KEY (id);
CREATE INDEX ON reco_maille_risque USING GIST (geom);
CREATE INDEX ON reco_maille_risque USING GIST (centroide);
ANALYZE reco_maille_risque;

-- Indicateurs globaux réutilisés dans les justifications
DROP TABLE IF EXISTS reco_stats;
CREATE TABLE reco_stats AS
SELECT
    (SELECT COUNT(*) FROM maille)                                        AS nb_mailles_total,
    (SELECT COUNT(*) FROM reco_maille_risque)                            AS nb_mailles_risque,
    (SELECT COALESCE(SUM(densite_bati), 0) * 10000 FROM maille)          AS bati_total_m2,
    (SELECT SUM(bati_m2) FROM reco_maille_risque)                        AS bati_risque_m2,
    (SELECT COUNT(*) FROM reco_maille_risque WHERE bati_m2 > 0)          AS nb_mailles_bati_risque,
    (SELECT COUNT(*) FROM infrastructure_secours)                        AS nb_secours;

-- -----------------------------------------------------------------------------
-- 3. Les 5 recommandations (rang = ordre de priorité)
--    Règle de priorisation : 1) sécurité des personnes avant les biens,
--    2) urgence (horizon), 3) importance de l'enjeu mesuré.
-- -----------------------------------------------------------------------------
INSERT INTO recommandation (code, rang, titre, utilisateurs_cibles, action, justification,
                            indicateur, horizon, couche, limites, calcul_id, modele_id)
SELECT v.*, p.calcul_id, p.modele_id
FROM param_recommandation p,
(VALUES
 ('R1', 1,
  'Prépositionner des moyens d''intervention dans les poches bâties exposées éloignées des secours',
  'Protection Civile, autorités locales',
  'Vérifier avec la Protection Civile l''implantation réelle de ses unités autour de chaque poche ; là où aucune unité n''est à moins de 3 km, installer avant la saison des pluies un dépôt de motopompes et de matériel d''évacuation au site proposé, en commençant par les poches au plus fort bâti exposé.',
  '', 'Bâti exposé dans les poches retenues', 'Immédiat', 'reco_zone + reco_point',
  'Distance euclidienne aux points de secours OSM (50 points, dont 4 casernes) : la couverture réelle de la Protection Civile est sous-représentée dans OSM.'),
 ('R2', 2,
  'Mettre en sûreté les établissements sensibles situés en zone à risque élevé',
  'Protection Civile, délégations Santé et Éducation, communes',
  'Pour chaque équipement listé : plan de mise en sûreté et d''évacuation, vérification des accès et des sous-sols, consigne de fermeture préventive en cas d''alerte orange.',
  '', 'Établissements sensibles en zone à risque élevé', 'Court terme', 'reco_point',
  'Inventaire OSM incomplet et types OSM non vérifiés (une pharmacie peut être étiquetée « hospital ») : relecture de la liste avant diffusion. La position d''un point ne dit rien de la hauteur du plancher.'),
 ('R3', 3,
  'Engager un plan d''action inondation dans les communes très prioritaires',
  'Communes, Agence Urbaine de Casablanca, Wilaya',
  'Lancer un diagnostic d''assainissement pluvial et un plan d''action communal, avec l''intervention type du cluster dominant de chaque commune.',
  '', 'Communes très prioritaires', 'Court terme', 'reco_zone',
  'Indice communal calculé sans le bâti exposé (non renseigné en phase 4) ; population estimée à densité uniforme.'),
 ('R4', 4,
  'Surveiller et drainer les tronçons du réseau routier principal exposés',
  'Gestionnaires de voirie, Casa Transports, Protection Civile',
  'Curage des avaloirs avant l''hiver, signalisation de coupure et itinéraires de délestage pour les tronçons listés ; les intégrer au calcul des itinéraires d''intervention.',
  '', 'Longueur de voirie principale exposée', 'Moyen terme', 'reco_ligne',
  'Seul le réseau principal (autoroute à secondaire) est dans la base ; résolution 100 m : un tronçon est exposé s''il traverse une maille à risque, sans hauteur d''eau.'),
 ('R5', 5,
  'Encadrer l''urbanisation des zones à risque élevé non bâties au contact de l''urbain',
  'Agence Urbaine de Casablanca, communes',
  'Inscrire ces zones dans les documents d''urbanisme (constructibilité conditionnée ou réservation pour bassins de rétention) avant qu''elles ne s''urbanisent.',
  '', 'Surface non bâtie à risque élevé au contact du bâti', 'Long terme', 'reco_zone',
  'Le bâti OSM est incomplet : une partie des zones « non bâties » peut déjà être construite.')
) AS v(code, rang, titre, utilisateurs_cibles, action, justification, indicateur, horizon, couche, limites);

-- -----------------------------------------------------------------------------
-- R1 — Poches bâties exposées éloignées des secours (DBSCAN sur les centroïdes)
-- -----------------------------------------------------------------------------
WITH p AS (SELECT * FROM param_recommandation),
cand AS (
    SELECT r.*
    FROM reco_maille_risque r, p
    WHERE r.bati_m2 > 0
      AND r.distance_secours_m > p.seuil_secours_m
),
cl AS (
    SELECT c.*,
           ST_ClusterDBSCAN(c.centroide, eps := (SELECT dbscan_eps_m FROM p),
                            minpoints := (SELECT dbscan_min_mailles FROM p)) OVER () AS cid
    FROM cand c
),
poche AS (
    SELECT cid,
           COUNT(*)                                     AS nb_mailles,
           SUM(bati_m2)                                 AS bati_m2,
           AVG(score_ahp)                               AS score_moyen,
           AVG(distance_secours_m)                      AS dist_moy,
           MODE() WITHIN GROUP (ORDER BY commune_id)    AS commune_id,
           MODE() WITHIN GROUP (ORDER BY secours_proche_nom) AS secours_proche,
           ST_Multi(ST_Union(geom))                     AS geom,
           -- point de prépositionnement = barycentre pondéré par le bâti
           ST_SetSRID(ST_MakePoint(SUM(ST_X(centroide) * bati_m2) / SUM(bati_m2),
                                   SUM(ST_Y(centroide) * bati_m2) / SUM(bati_m2)), 26191) AS site
    FROM cl
    WHERE cid IS NOT NULL
    GROUP BY cid
),
top AS (
    SELECT ROW_NUMBER() OVER (ORDER BY bati_m2 DESC) AS rang_local, *
    FROM poche
    ORDER BY bati_m2 DESC
    LIMIT (SELECT r1_nb_poches FROM p)
),
ins_zone AS (
    INSERT INTO reco_zone (recommandation_id, rang_local, commune_id, libelle, nb_mailles,
                           surface_ha, bati_expose_m2, score_moyen, distance_secours_m, detail, geom)
    SELECT (SELECT id FROM recommandation WHERE code = 'R1'), t.rang_local, t.commune_id,
           format('Poche %s — %s', t.rang_local, c.nom),
           t.nb_mailles, ROUND(ST_Area(t.geom)::numeric / 10000, 1), ROUND(t.bati_m2::numeric),
           ROUND(t.score_moyen::numeric, 3), ROUND(t.dist_moy::numeric),
           jsonb_build_object('secours_le_plus_proche', t.secours_proche), t.geom
    FROM top t LEFT JOIN commune c ON c.id = t.commune_id
    RETURNING 1   -- un CTE d'écriture s'exécute même s'il n'est pas relu
)
INSERT INTO reco_point (recommandation_id, rang_local, commune_id, nom, categorie,
                        score_ahp, distance_secours_m, detail, geom)
SELECT (SELECT id FROM recommandation WHERE code = 'R1'), t.rang_local, t.commune_id,
       format('Site de prépositionnement %s — %s', t.rang_local, c.nom),
       'site_prepositionnement', ROUND(t.score_moyen::numeric, 3), ROUND(t.dist_moy::numeric),
       jsonb_build_object('bati_expose_m2', ROUND(t.bati_m2::numeric),
                          'nb_mailles', t.nb_mailles),
       t.site
FROM top t LEFT JOIN commune c ON c.id = t.commune_id;

-- -----------------------------------------------------------------------------
-- R2 — Équipements sensibles dans une maille à risque élevé
-- -----------------------------------------------------------------------------
INSERT INTO reco_point (recommandation_id, rang_local, commune_id, nom, categorie, fclass,
                        score_ahp, distance_secours_m, detail, geom)
SELECT (SELECT id FROM recommandation WHERE code = 'R2'),
       ROW_NUMBER() OVER (ORDER BY array_position(p.fclass_sensibles, e.fclass::text),
                                   r.score_ahp DESC, e.fid),
       r.commune_id,
       COALESCE(NULLIF(e.name, ''), initcap(e.fclass) || ' (sans nom OSM)'),
       e.categorie, e.fclass,
       ROUND(r.score_ahp::numeric, 3), ROUND(r.distance_secours_m::numeric),
       jsonb_build_object('osm_id', e.osm_id, 'poids', e.poids,
                          'classe_ahp', r.classe, 'priorite_gmm', r.priorite_gmm,
                          'niveau_desserte', r.niveau_desserte),
       e.geom
FROM equipement_poi e
JOIN reco_maille_risque r ON ST_Within(e.geom, r.geom)
JOIN param_recommandation p ON e.fclass::text = ANY (p.fclass_sensibles);

-- -----------------------------------------------------------------------------
-- R3 — Communes très prioritaires (classement phase 4, enrichi ici)
-- -----------------------------------------------------------------------------
WITH p AS (SELECT * FROM param_recommandation),
expo AS (
    SELECT commune_id, COUNT(*) AS nb_mailles, SUM(bati_m2) AS bati_m2
    FROM reco_maille_risque GROUP BY commune_id
)
INSERT INTO reco_zone (recommandation_id, rang_local, commune_id, libelle, nb_mailles, surface_ha,
                       bati_expose_m2, population_est, score_moyen, detail, geom)
SELECT (SELECT id FROM recommandation WHERE code = 'R3'),
       pc.rang_priorite, c.id, c.nom,
       COALESCE(x.nb_mailles, 0), COALESCE(x.nb_mailles, 0),          -- 1 maille = 1 ha
       ROUND(COALESCE(x.bati_m2, 0)::numeric),
       -- population de la commune x part de sa surface en risque élevé (densité uniforme)
       ROUND((c.densite_hab_km2 * COALESCE(x.nb_mailles, 0) / 100.0)::numeric),
       ROUND(pc.score_moyen::numeric, 3),
       jsonb_build_object('indice_priorite', ROUND(pc.indice_priorite::numeric, 3),
                          'pct_zones_elevees', ROUND(pc.pct_zones_elevees::numeric, 1),
                          'intervention', ct.intervention,
                          'cluster_dominant', ct.libelle,
                          'population_commune', ROUND((c.densite_hab_km2 * ST_Area(c.geom) / 1e6)::numeric)),
       ST_Multi(ST_SimplifyPreserveTopology(c.geom, 35))
FROM priorite_commune pc
JOIN p ON pc.calcul_id = p.calcul_id
JOIN commune c ON c.id = pc.commune_id
LEFT JOIN cluster_typologie ct ON ct.id = pc.cluster_dominant_id
LEFT JOIN expo x ON x.commune_id = c.id
WHERE pc.recommandation LIKE 'Très prioritaire%';

-- -----------------------------------------------------------------------------
-- R4 — Tronçons du réseau principal traversant des mailles à risque élevé
-- -----------------------------------------------------------------------------
WITH p AS (SELECT * FROM param_recommandation),
morceau AS (
    SELECT r.fid, r.nom_rue, r.type_voie, m.commune_id, m.score_ahp,
           ST_CollectionExtract(ST_Intersection(r.geom, m.geom), 2) AS g
    FROM route r
    JOIN reco_maille_risque m ON ST_Intersects(r.geom, m.geom)
),
troncon AS (
    SELECT fid, nom_rue, type_voie,
           MODE() WITHIN GROUP (ORDER BY commune_id)      AS commune_id,
           SUM(ST_Length(g) * score_ahp) / NULLIF(SUM(ST_Length(g)), 0) AS score_moyen,
           ST_Multi(ST_LineMerge(ST_Union(g)))           AS geom
    FROM morceau
    WHERE NOT ST_IsEmpty(g)
    GROUP BY fid, nom_rue, type_voie
)
INSERT INTO reco_ligne (recommandation_id, rang_local, commune_id, route_fid, nom_rue, type_voie,
                        longueur_exposee_m, score_moyen, geom)
SELECT (SELECT id FROM recommandation WHERE code = 'R4'),
       -- classement : longueur exposée pondérée par l'importance de la voie
       ROW_NUMBER() OVER (ORDER BY ST_Length(t.geom) * CASE t.type_voie WHEN 'motorway' THEN 4
                                   WHEN 'trunk' THEN 3 WHEN 'primary' THEN 2 ELSE 1 END DESC),
       t.commune_id, t.fid, t.nom_rue, t.type_voie,
       ROUND(ST_Length(t.geom)::numeric), ROUND(t.score_moyen::numeric, 3),
       ST_Multi(ST_CollectionExtract(t.geom, 2))
FROM troncon t, p
WHERE ST_Length(t.geom) >= p.r4_longueur_min_m;

-- -----------------------------------------------------------------------------
-- R5 — Front d'urbanisation : risque élevé, non bâti, à moins de 500 m du bâti
-- -----------------------------------------------------------------------------
WITH p AS (SELECT * FROM param_recommandation),
bati AS (SELECT centroide FROM maille WHERE densite_bati > 0),
front AS (
    SELECT r.id, r.geom, r.commune_id, r.score_ahp
    FROM reco_maille_risque r, p
    WHERE r.bati_m2 = 0
      AND EXISTS (SELECT 1 FROM bati b WHERE ST_DWithin(r.centroide, b.centroide, p.r5_distance_bati_m))
),
zone AS (
    SELECT commune_id, COUNT(*) AS nb, AVG(score_ahp) AS score,
           (ST_Dump(ST_Union(geom))).geom AS g
    FROM front GROUP BY commune_id
),
zone_ok AS (
    SELECT z.*, ST_Area(z.g) / 10000 AS ha
    FROM zone z, p
    WHERE ST_Area(z.g) / 10000 >= p.r5_surface_min_ha
)
INSERT INTO reco_zone (recommandation_id, rang_local, commune_id, libelle, nb_mailles,
                       surface_ha, score_moyen, geom)
SELECT (SELECT id FROM recommandation WHERE code = 'R5'),
       ROW_NUMBER() OVER (ORDER BY z.ha DESC), z.commune_id,
       format('Zone à encadrer — %s', c.nom),
       ROUND(z.ha)::int, ROUND(z.ha::numeric, 1),
       ROUND(z.score::numeric, 3),   -- score moyen du front de la commune
       ST_Multi(z.g)
FROM zone_ok z LEFT JOIN commune c ON c.id = z.commune_id;

-- -----------------------------------------------------------------------------
-- 4. Indicateurs, seuils et justifications chiffrées (générés depuis les données)
-- -----------------------------------------------------------------------------
-- R1
UPDATE recommandation r SET
    valeur_indicateur = q.bati, unite = 'm²',
    seuil_declenchement = format('Poche d''au moins %s mailles bâties à risque élevé, à plus de %s km d''un point de secours',
                                 p.dbscan_min_mailles, reco_fmt(p.seuil_secours_m / 1000, 0)),
    justification = format(
      'Le bâti OSM situé en zone à risque élevé couvre %s m² (%s %% du bâti de la région) ; %s m² se trouvent à plus de %s km d''un point de secours. '
      'Les %s plus grandes poches regroupent %s m² de bâti exposé sur %s ha, à %s km en moyenne du point de secours le plus proche. '
      'La base ne compte que %s points de secours (police, gendarmerie, pompiers) pour toute la région.',
      reco_fmt(s.bati_risque_m2), reco_fmt(100 * s.bati_risque_m2 / NULLIF(s.bati_total_m2, 0), 1),
      reco_fmt(q.bati_loin), reco_fmt(p.seuil_secours_m / 1000, 0),
      q.n, reco_fmt(q.bati), reco_fmt(q.mailles), reco_fmt(q.dist / 1000, 1), s.nb_secours)
FROM param_recommandation p, reco_stats s,
     (SELECT COUNT(*) n, SUM(z.bati_expose_m2) bati, SUM(z.nb_mailles) mailles,
             SUM(z.distance_secours_m * z.bati_expose_m2) / NULLIF(SUM(z.bati_expose_m2), 0) dist,
             (SELECT SUM(bati_m2) FROM reco_maille_risque, param_recommandation pp
               WHERE distance_secours_m > pp.seuil_secours_m) bati_loin
      FROM reco_zone z JOIN recommandation rr ON rr.id = z.recommandation_id AND rr.code = 'R1') q
WHERE r.code = 'R1';

-- R2
UPDATE recommandation r SET
    valeur_indicateur = q.n, unite = 'établissements',
    seuil_declenchement = 'Établissement de soins, d''enseignement, d''accueil ou de gestion de crise situé dans une maille de classe AHP >= 4 et de priorité GMM <= 2',
    justification = format(
      '%s établissements sensibles sont situés dans une maille à risque élevé (%s), dont %s à plus de %s km d''un point de secours. '
      'S''y ajoutent %s pharmacies, non listées une à une mais utiles pour l''alerte de proximité.',
      q.n, q.detail, q.loin, reco_fmt(p.seuil_secours_m / 1000, 0), q.pharma)
FROM param_recommandation p,
     (SELECT COUNT(*) n,
             COUNT(*) FILTER (WHERE distance_secours_m > (SELECT seuil_secours_m FROM param_recommandation)) loin,
             (SELECT string_agg(format('%s %s', k.nb, k.fclass), ', ' ORDER BY k.nb DESC, k.fclass)
                FROM (SELECT fclass, COUNT(*) nb FROM reco_point rp
                      JOIN recommandation x ON x.id = rp.recommandation_id AND x.code = 'R2'
                      GROUP BY fclass) k) detail,
             (SELECT COUNT(*) FROM equipement_poi e
               WHERE e.fclass = 'pharmacy'
                 AND EXISTS (SELECT 1 FROM reco_maille_risque m WHERE ST_Within(e.geom, m.geom))) pharma
      FROM reco_point rp JOIN recommandation x ON x.id = rp.recommandation_id AND x.code = 'R2') q
WHERE r.code = 'R2';

-- R3
UPDATE recommandation r SET
    valeur_indicateur = q.n, unite = 'communes',
    seuil_declenchement = 'Commune classée « très prioritaire » par l''indice de priorité communal de la phase 4 (10 % des meilleurs rangs)',
    justification = format(
      '%s communes sur %s sont « très prioritaires » ; leur part de mailles en priorité GMM 1–2 va de %s à %s %%. '
      'Elles regroupent %s ha à risque élevé, %s m² de bâti exposé et environ %s habitants dans ces zones (RGPH 2024, densité supposée uniforme). '
      'En tête : %s.',
      q.n, (SELECT COUNT(*) FROM commune),
      reco_fmt(q.pct_min, 1), reco_fmt(q.pct_max, 1),
      reco_fmt(q.ha), reco_fmt(q.bati), reco_fmt(q.pop), q.tete)
FROM (SELECT COUNT(*) n, SUM(surface_ha) ha, SUM(bati_expose_m2) bati, SUM(population_est) pop,
             MIN((detail->>'pct_zones_elevees')::numeric) pct_min,
             MAX((detail->>'pct_zones_elevees')::numeric) pct_max,
             (SELECT string_agg(libelle, ', ' ORDER BY rang_local)
                FROM (SELECT libelle, rang_local FROM reco_zone z2
                      JOIN recommandation x2 ON x2.id = z2.recommandation_id AND x2.code = 'R3'
                      ORDER BY rang_local LIMIT 3) t) tete
      FROM reco_zone z JOIN recommandation x ON x.id = z.recommandation_id AND x.code = 'R3') q
WHERE r.code = 'R3';

-- R4
UPDATE recommandation r SET
    valeur_indicateur = ROUND(q.km, 1), unite = 'km',
    seuil_declenchement = format('Tronçon du réseau principal traversant au moins %s m de mailles à risque élevé', p.r4_longueur_min_m),
    justification = format(
      '%s tronçons du réseau principal traversent des mailles à risque élevé sur au moins %s m chacun, soit %s km exposés (%s %% des %s km de réseau principal de la base). '
      'Par type de voie : %s.',
      q.n, p.r4_longueur_min_m, reco_fmt(q.km, 1),
      reco_fmt(100 * q.km / NULLIF(q.km_total, 0), 1), reco_fmt(q.km_total), q.detail)
FROM param_recommandation p,
     (SELECT COUNT(*) n, SUM(longueur_exposee_m) / 1000 km,
             (SELECT SUM(ST_Length(geom)) / 1000 FROM route)::numeric km_total,
             (SELECT string_agg(format('%s %s km', k.type_voie, reco_fmt(k.km, 1)), ', ' ORDER BY k.km DESC)
                FROM (SELECT type_voie, SUM(longueur_exposee_m) / 1000 km FROM reco_ligne l
                      JOIN recommandation x ON x.id = l.recommandation_id AND x.code = 'R4'
                      GROUP BY type_voie) k) detail
      FROM reco_ligne l JOIN recommandation x ON x.id = l.recommandation_id AND x.code = 'R4') q
WHERE r.code = 'R4';

-- R5
UPDATE recommandation r SET
    valeur_indicateur = ROUND(q.ha), unite = 'ha',
    seuil_declenchement = format('Zone d''au moins %s ha, non bâtie, à risque élevé, à moins de %s m d''une maille bâtie',
                                 reco_fmt(p.r5_surface_min_ha), reco_fmt(p.r5_distance_bati_m)),
    justification = format(
      '%s zones non bâties à risque élevé touchent le front urbain (moins de %s m du bâti), pour %s ha au total. '
      'Les plus étendues sont à %s. Les urbaniser ajouterait des enjeux là où l''aléa est déjà le plus fort.',
      q.n, reco_fmt(p.r5_distance_bati_m), reco_fmt(q.ha), q.tete)
FROM param_recommandation p,
     (SELECT COUNT(*) n, SUM(surface_ha) ha,
             (SELECT string_agg(format('%s (%s ha)', regexp_replace(libelle, '^Zone à encadrer — ', ''), reco_fmt(surface_ha)), ', ' ORDER BY rang_local)
                FROM (SELECT libelle, surface_ha, rang_local FROM reco_zone z2
                      JOIN recommandation x2 ON x2.id = z2.recommandation_id AND x2.code = 'R5'
                      ORDER BY rang_local LIMIT 3) t) tete
      FROM reco_zone z JOIN recommandation x ON x.id = z.recommandation_id AND x.code = 'R5') q
WHERE r.code = 'R5';

-- -----------------------------------------------------------------------------
-- 5. Vues de diffusion (GeoServer WMS/WFS, pg_featureserv, webmap)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW pub_reco_zone AS
SELECT z.id, r.code, r.rang, r.titre, r.horizon, z.rang_local, z.libelle,
       c.nom AS commune, z.nb_mailles, z.surface_ha, z.bati_expose_m2, z.population_est,
       z.score_moyen, z.distance_secours_m, z.detail::text AS detail, z.geom
FROM reco_zone z
JOIN recommandation r ON r.id = z.recommandation_id
LEFT JOIN commune c   ON c.id = z.commune_id;

CREATE OR REPLACE VIEW pub_reco_point AS
SELECT p.id, r.code, r.rang, r.titre, r.horizon, p.rang_local, p.nom, p.categorie, p.fclass,
       c.nom AS commune, p.score_ahp, p.distance_secours_m, p.detail::text AS detail, p.geom
FROM reco_point p
JOIN recommandation r ON r.id = p.recommandation_id
LEFT JOIN commune c   ON c.id = p.commune_id;

CREATE OR REPLACE VIEW pub_reco_ligne AS
SELECT l.id, r.code, r.rang, r.titre, r.horizon, l.rang_local, l.nom_rue, l.type_voie,
       c.nom AS commune, l.longueur_exposee_m, l.score_moyen, l.geom
FROM reco_ligne l
JOIN recommandation r ON r.id = l.recommandation_id
LEFT JOIN commune c   ON c.id = l.commune_id;

ANALYZE recommandation; ANALYZE reco_zone; ANALYZE reco_point; ANALYZE reco_ligne;

-- -----------------------------------------------------------------------------
-- 6. Contrôles
-- -----------------------------------------------------------------------------
SELECT r.rang, r.code, r.valeur_indicateur, r.unite,
       (SELECT COUNT(*) FROM reco_zone  WHERE recommandation_id = r.id) AS nb_zones,
       (SELECT COUNT(*) FROM reco_point WHERE recommandation_id = r.id) AS nb_points,
       (SELECT COUNT(*) FROM reco_ligne WHERE recommandation_id = r.id) AS nb_lignes
FROM recommandation r ORDER BY r.rang;

SELECT 'reco_zone' AS couche, COUNT(*) FILTER (WHERE NOT ST_IsValid(geom)) AS invalides,
       COUNT(*) FILTER (WHERE ST_SRID(geom) <> 26191) AS srid_faux FROM reco_zone
UNION ALL SELECT 'reco_point', COUNT(*) FILTER (WHERE NOT ST_IsValid(geom)),
       COUNT(*) FILTER (WHERE ST_SRID(geom) <> 26191) FROM reco_point
UNION ALL SELECT 'reco_ligne', COUNT(*) FILTER (WHERE NOT ST_IsValid(geom)),
       COUNT(*) FILTER (WHERE ST_SRID(geom) <> 26191) FROM reco_ligne;
