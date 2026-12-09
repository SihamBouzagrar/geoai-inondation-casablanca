-- =============================================================================
-- question2_jointures_spatiales.sql
-- Question 2 : Jointures spatiales d'enrichissement (commune & zone_secours)
-- Base : geoai_casablanca | CRS : EPSG:26191
-- =============================================================================

-- 1. Rattachement de maille à commune (centroïde, puis repli au plus proche voisin)
UPDATE maille m
SET commune_id = c.id
FROM commune c
WHERE ST_Within(m.centroide, c.geom)
  AND m.commune_id IS NULL;

UPDATE maille m
SET commune_id = sub.commune_id
FROM (
    SELECT
        m2.id AS maille_id,
        (
            SELECT c.id
            FROM commune c
            ORDER BY m2.centroide <-> c.geom
            LIMIT 1
        ) AS commune_id
    FROM maille m2
    WHERE m2.commune_id IS NULL
) sub
WHERE m.id = sub.maille_id;

-- 2. Création des zones de service des secours (Voronoï sur infrastructure_secours)
CREATE TABLE IF NOT EXISTS zone_secours (
    id              SERIAL PRIMARY KEY,
    secours_fid     INTEGER NOT NULL REFERENCES infrastructure_secours(fid) ON DELETE CASCADE,
    nom_secours     TEXT,
    fclass          VARCHAR(80),
    categorie       VARCHAR(80),
    geom            GEOMETRY(MULTIPOLYGON, 26191) NOT NULL,
    CONSTRAINT zone_secours_geom_valid CHECK (ST_IsValid(geom))
);

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'maille' AND column_name = 'zone_secours_id'
    ) THEN
        UPDATE maille SET zone_secours_id = NULL WHERE zone_secours_id IS NOT NULL;
    END IF;
END $$;

DELETE FROM zone_secours;

WITH emprise AS (
    SELECT ST_UnaryUnion(ST_Collect(geom)) AS geom
    FROM commune
),
voronoi AS (
    SELECT (ST_Dump(ST_VoronoiPolygons(ST_Collect(geom)))).geom AS poly_geom
    FROM infrastructure_secours
)
INSERT INTO zone_secours (secours_fid, nom_secours, fclass, categorie, geom)
SELECT
    s.fid,
    COALESCE(s.name, s.fclass, 'Secours #' || s.fid),
    s.fclass,
    s.categorie,
    ST_Multi(ST_MakeValid(ST_Intersection(v.poly_geom, e.geom))) AS geom
FROM voronoi v
CROSS JOIN emprise e
JOIN infrastructure_secours s
  ON ST_Within(s.geom, v.poly_geom)
WHERE NOT ST_IsEmpty(ST_Intersection(v.poly_geom, e.geom));

CREATE INDEX IF NOT EXISTS idx_zone_secours_geom ON zone_secours USING GIST (geom);

-- 3. Enrichissement de la table maille avec zone_secours
ALTER TABLE maille
    ADD COLUMN IF NOT EXISTS zone_secours_id     INTEGER REFERENCES zone_secours(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS secours_proche_nom  TEXT,
    ADD COLUMN IF NOT EXISTS distance_secours_m  DOUBLE PRECISION,
    ADD COLUMN IF NOT EXISTS niveau_desserte     VARCHAR(30);

CREATE INDEX IF NOT EXISTS idx_maille_zone_secours ON maille (zone_secours_id);

UPDATE maille m
SET
    zone_secours_id    = zs.id,
    secours_proche_nom = zs.nom_secours
FROM zone_secours zs
WHERE ST_Within(m.centroide, zs.geom);

UPDATE maille m
SET
    distance_secours_m = ROUND(sub.dist_m::NUMERIC, 2),
    niveau_desserte = CASE
        WHEN sub.dist_m <= 1000 THEN 'Très bien desservi (< 1 km)'
        WHEN sub.dist_m <= 3000 THEN 'Desservi (1-3 km)'
        WHEN sub.dist_m <= 5000 THEN 'Desserte moyenne (3-5 km)'
        ELSE 'Sous-desservi (> 5 km)'
    END
FROM (
    SELECT
        m2.id AS maille_id,
        ST_Distance(m2.centroide, s.geom) AS dist_m
    FROM maille m2
    JOIN zone_secours zs ON zs.id = m2.zone_secours_id
    JOIN infrastructure_secours s ON s.fid = zs.secours_fid
) sub
WHERE m.id = sub.maille_id;

-- 4. Mise à jour de la vue v_maille_risque (prête pour diffusion Question 3)
DROP VIEW IF EXISTS v_maille_risque;
CREATE VIEW v_maille_risque AS
SELECT
    m.id,
    m.geom,
    m.centroide,
    m.taille_m,
    m.commune_id,
    c.nom               AS nom_commune,
    c.code_commune,
    c.densite_hab_km2,
    m.zone_secours_id,
    m.secours_proche_nom,
    m.distance_secours_m,
    m.niveau_desserte,
    m.pente_moy, m.hand_moy, m.twi_moy,
    m.pct_impermeable, m.ruissel_moy,
    m.densite_bati, m.densite_routes,
    m.distance_oued, m.indice_equip, m.distance_secours,
    s.valeur            AS score_ahp,
    s.classe            AS classe_risque,
    a.cluster_id,
    ct.libelle          AS cluster_libelle,
    ct.priorite         AS cluster_priorite
FROM maille m
LEFT JOIN commune c             ON c.id = m.commune_id
LEFT JOIN score_risque s        ON s.maille_id = m.id
LEFT JOIN affectation_cluster a ON a.maille_id = m.id
LEFT JOIN cluster_typologie ct  ON ct.id = a.cluster_id;

ANALYZE maille;
ANALYZE zone_secours;