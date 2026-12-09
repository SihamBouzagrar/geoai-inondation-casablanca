-- =============================================================
-- 06_generalisation_agregation.sql (EPSG:26191)
-- psql -h localhost -U postgres -d geoai_casablanca -v ON_ERROR_STOP=1 -f .\scripts\06_generalisation_agregation.sql
--
-- =============================================================

-- 0. Paramètres : scénario AHP et modèle de clustering retenus (modifiables)
DROP TABLE IF EXISTS param_diffusion;
CREATE TABLE param_diffusion AS
SELECT (SELECT MAX(id) FROM calcul_ahp)        AS calcul_id,
       (SELECT MAX(id) FROM modele_clustering) AS modele_id;

-- Index utiles pour les agrégations
CREATE INDEX IF NOT EXISTS idx_maille_commune  ON maille (commune_id);
CREATE INDEX IF NOT EXISTS idx_maille_centroide ON maille USING GIST (centroide);
CREATE INDEX IF NOT EXISTS idx_score_maille    ON score_risque (maille_id, calcul_id);
CREATE INDEX IF NOT EXISTS idx_affect_maille   ON affectation_cluster (maille_id, modele_id);

-- 1. Communes : une table par échelle (agrégation = priorite_commune)
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('25k', 5), ('100k', 35), ('250k', 150)) v(suffixe, tol) LOOP
    EXECUTE format('DROP TABLE IF EXISTS pub_commune_%s', r.suffixe);
    EXECUTE format($q$
      CREATE TABLE pub_commune_%s AS
      SELECT
          c.id, c.nom, c.code_commune, c.densite_hab_km2,
          p.cluster_dominant_id, ct.libelle AS cluster_libelle, ct.priorite AS priorite_cluster,
          p.pct_zones_elevees, p.score_moyen, p.score_max, p.bati_expose_m2,
          p.indice_priorite, p.rang_priorite, p.recommandation,
          ST_Multi(ST_SimplifyPreserveTopology(c.geom, %s))::geometry(MULTIPOLYGON, 26191) AS geom
      FROM commune c
      LEFT JOIN priorite_commune p ON p.commune_id = c.id
                                  AND p.calcul_id = (SELECT calcul_id FROM param_diffusion)
      LEFT JOIN cluster_typologie ct ON ct.id = p.cluster_dominant_id
    $q$, r.suffixe, r.tol);
    EXECUTE format('ALTER TABLE pub_commune_%s ADD PRIMARY KEY (id)', r.suffixe);
    EXECUTE format('CREATE INDEX ON pub_commune_%s USING GIST (geom)', r.suffixe);
  END LOOP;
END $$;
-- Variante PostGIS >= 3.6 (frontières partagées conservées, comme coverage_simplify du notebook) :
--   ST_Multi(ST_CoverageSimplify(c.geom, 35) OVER ())  à la place de ST_SimplifyPreserveTopology

-- 2. Zones de service des secours : agrégation des mailles + simplification 25 m
DROP TABLE IF EXISTS pub_zone_secours;
CREATE TABLE pub_zone_secours AS
WITH agg AS (
    SELECT m.zone_secours_id,
           COUNT(*)                          AS nb_mailles,
           AVG(s.valeur)                     AS score_moyen,
           COUNT(*) FILTER (WHERE s.classe >= 3) AS nb_mailles_risque_eleve,
           AVG(m.distance_secours_m)         AS distance_moy_m
    FROM maille m
    JOIN score_risque s ON s.maille_id = m.id
                       AND s.calcul_id = (SELECT calcul_id FROM param_diffusion)
    WHERE m.zone_secours_id IS NOT NULL
    GROUP BY m.zone_secours_id
)
SELECT zs.id, zs.nom_secours, zs.fclass, zs.categorie,
       a.nb_mailles,
       ROUND(a.score_moyen::numeric, 3)     AS score_moyen,
       a.nb_mailles_risque_eleve,
       ROUND(a.distance_moy_m::numeric, 0)  AS distance_moy_m,
       ST_Multi(ST_SimplifyPreserveTopology(zs.geom, 25))::geometry(MULTIPOLYGON, 26191) AS geom
FROM zone_secours zs
LEFT JOIN agg a ON a.zone_secours_id = zs.id;
ALTER TABLE pub_zone_secours ADD PRIMARY KEY (id);
CREATE INDEX ON pub_zone_secours USING GIST (geom);

-- 3. Mailles agrégées à 500 m (niveau intermédiaire pour la webmap)
DROP TABLE IF EXISTS pub_maille_500m;
CREATE TABLE pub_maille_500m AS
SELECT t.gx, t.gy,
       COUNT(*)                                     AS nb_mailles,
       ROUND(AVG(t.valeur)::numeric, 3)             AS score_moyen,
       MAX(t.classe)                                AS classe_max,
       ROUND(AVG(t.distance_secours_m)::numeric, 0) AS distance_secours_moy,
       ST_MakeEnvelope(t.gx*500, t.gy*500, t.gx*500+500, t.gy*500+500, 26191)::geometry(POLYGON, 26191) AS geom
FROM (
    SELECT FLOOR(ST_X(m.centroide)/500)::int AS gx,
           FLOOR(ST_Y(m.centroide)/500)::int AS gy,
           s.valeur, s.classe, m.distance_secours_m
    FROM maille m
    JOIN score_risque s ON s.maille_id = m.id
                       AND s.calcul_id = (SELECT calcul_id FROM param_diffusion)
) t
GROUP BY t.gx, t.gy;
ALTER TABLE pub_maille_500m ADD COLUMN id SERIAL PRIMARY KEY;
CREATE INDEX ON pub_maille_500m USING GIST (geom);

-- 4. Zones homogènes de risque (typologie GMM) : ST_Union par commune + cluster,
--    suppression des zones < 20 000 m², simplification 80 m (échelle 1:100 000)
--    ATTENTION : bloc lourd sur ~4M de mailles (plusieurs minutes, voire plus)
DROP TABLE IF EXISTS pub_zones_gmm_100k;
CREATE TABLE pub_zones_gmm_100k AS
WITH u AS (
    SELECT m.commune_id, a.cluster_id, ct.priorite, ct.libelle,
           (ST_Dump(ST_Union(m.geom))).geom AS g
    FROM maille m
    JOIN affectation_cluster a ON a.maille_id = m.id
                              AND a.modele_id = (SELECT modele_id FROM param_diffusion)
    JOIN cluster_typologie ct  ON ct.id = a.cluster_id
    GROUP BY m.commune_id, a.cluster_id, ct.priorite, ct.libelle
)
SELECT ROW_NUMBER() OVER ()::int AS id,
       commune_id, cluster_id, priorite AS gmm_priorite, libelle AS gmm_libelle,
       ROUND((ST_Area(g) / 10000.0)::numeric, 2) AS surface_ha,
       ST_SimplifyPreserveTopology(g, 80)::geometry(POLYGON, 26191) AS geom
FROM u
WHERE ST_Area(g) >= 20000;
DELETE FROM pub_zones_gmm_100k WHERE geom IS NULL OR ST_IsEmpty(geom);
ALTER TABLE pub_zones_gmm_100k ADD PRIMARY KEY (id);
CREATE INDEX ON pub_zones_gmm_100k USING GIST (geom);

-- 5. Équipements et secours par commune (rattachement spatial)
DROP TABLE IF EXISTS pub_commune_equipements;
CREATE TABLE pub_commune_equipements AS
SELECT c.id AS commune_id, c.nom,
       (SELECT COUNT(*) FROM equipement_poi e WHERE ST_Within(e.geom, c.geom))           AS nb_equipements,
       (SELECT COUNT(*) FROM infrastructure_secours i WHERE ST_Within(i.geom, c.geom))   AS nb_secours
FROM commune c;

-- 6. Contrôle qualité avant / après généralisation
SELECT 'commune brute'  AS couche, SUM(ST_NPoints(geom)) AS sommets FROM commune
UNION ALL SELECT 'commune 25k',  SUM(ST_NPoints(geom)) FROM pub_commune_25k
UNION ALL SELECT 'commune 100k', SUM(ST_NPoints(geom)) FROM pub_commune_100k
UNION ALL SELECT 'commune 250k', SUM(ST_NPoints(geom)) FROM pub_commune_250k;

ANALYZE pub_commune_100k; ANALYZE pub_zone_secours; ANALYZE pub_maille_500m; ANALYZE pub_zones_gmm_100k;