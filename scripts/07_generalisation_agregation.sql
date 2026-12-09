-- =============================================================
-- 07_generalisation_agregation.sql (EPSG:26191)
-- psql -h localhost -U postgres -d geoai_casablanca -v ON_ERROR_STOP=1 -f .\scripts\07_generalisation_agregation.sql

-- =============================================================

-- 1. Communes : agrégation + géométrie simplifiée (10 m)
DROP MATERIALIZED VIEW IF EXISTS v_commune_priorite;
CREATE MATERIALIZED VIEW v_commune_priorite AS
SELECT
    c.id, c.nom, c.code_commune, c.densite_hab_km2,
    p.calcul_id, p.cluster_dominant_id, p.pct_zones_elevees,
    p.score_moyen, p.score_max, p.bati_expose_m2,
    p.indice_priorite, p.rang_priorite, p.recommandation,
    ST_Multi(ST_SimplifyPreserveTopology(c.geom, 10))::geometry(MULTIPOLYGON, 26191) AS geom
FROM commune c
JOIN priorite_commune p ON p.commune_id = c.id;
CREATE INDEX ON v_commune_priorite USING GIST (geom);

-- 2. Zones de secours : agrégation des mailles + géométrie simplifiée (25 m)
DROP MATERIALIZED VIEW IF EXISTS v_zone_secours_agg;
CREATE MATERIALIZED VIEW v_zone_secours_agg AS
SELECT
    zs.id, zs.nom_secours, zs.fclass, zs.categorie,
    COUNT(m.id)                                  AS nb_mailles,
    ROUND(AVG(s.valeur)::numeric, 3)             AS score_moyen,
    COUNT(*) FILTER (WHERE s.classe >= 3)        AS nb_mailles_risque_eleve,
    ROUND(AVG(m.distance_secours_m)::numeric, 0) AS distance_moy_m,
    ST_Multi(ST_SimplifyPreserveTopology(zs.geom, 25))::geometry(MULTIPOLYGON, 26191) AS geom
FROM zone_secours zs
LEFT JOIN maille m        ON m.zone_secours_id = zs.id
LEFT JOIN score_risque s  ON s.maille_id = m.id
GROUP BY zs.id;
CREATE INDEX ON v_zone_secours_agg USING GIST (geom);

-- 3. Mailles agrégées à 500 m (niveau de zoom intermédiaire)
DROP TABLE IF EXISTS maille_500m;
CREATE TABLE maille_500m AS
SELECT
    t.gx, t.gy,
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
) t
GROUP BY t.gx, t.gy;
ALTER TABLE maille_500m ADD COLUMN id SERIAL PRIMARY KEY;
CREATE INDEX ON maille_500m USING GIST (geom);

-- 4. Enrichissement POI / infrastructures par commune (rattachement spatial)
DROP VIEW IF EXISTS v_commune_equipements;
CREATE VIEW v_commune_equipements AS
SELECT c.id AS commune_id, c.nom,
       (SELECT COUNT(*) FROM equipement_poi e WHERE ST_Within(e.geom, c.geom)) AS nb_equipements,
       (SELECT COUNT(*) FROM infrastructure_secours i WHERE ST_Within(i.geom, c.geom)) AS nb_secours
FROM commune c;

ANALYZE maille_500m;