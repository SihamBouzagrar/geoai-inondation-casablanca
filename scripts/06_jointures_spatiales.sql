-- =============================================================================
-- 06_jointures_spatiales.sql
-- Question 2 : jointures spatiales d'enrichissement (commune, zone de service)
-- Base : geoai_casablanca | CRS : EPSG:26191
-- 
-- =============================================================================

-- 0. Index spatiaux (indispensables sur ~4M de mailles)
CREATE INDEX IF NOT EXISTS idx_maille_centroide ON maille USING GIST (centroide);
CREATE INDEX IF NOT EXISTS idx_maille_commune   ON maille (commune_id);
CREATE INDEX IF NOT EXISTS idx_commune_geom     ON commune USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_secours_geom     ON infrastructure_secours USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_poi_geom         ON equipement_poi USING GIST (geom);

-- 1. Rattachement maille -> commune
--    a) centroïde dans le polygone communal
UPDATE maille m
SET commune_id = c.id
FROM commune c
WHERE m.commune_id IS NULL
  AND ST_Within(m.centroide, c.geom);

--    b) repli : commune la plus proche (centroïde en bordure, littoral, trou)
UPDATE maille m
SET commune_id = (
    SELECT c.id FROM commune c
    ORDER BY m.centroide <-> c.geom
    LIMIT 1
)
WHERE m.commune_id IS NULL;

-- 2. Structures d'enrichissement (créées avant toute remise à zéro)
CREATE TABLE IF NOT EXISTS zone_secours (
    id           SERIAL PRIMARY KEY,
    secours_fid  INTEGER NOT NULL REFERENCES infrastructure_secours(fid) ON DELETE CASCADE,
    nom_secours  TEXT,
    fclass       VARCHAR(80),
    categorie    VARCHAR(80),
    geom         GEOMETRY(MULTIPOLYGON, 26191) NOT NULL,
    CONSTRAINT zone_secours_geom_valid CHECK (ST_IsValid(geom))
);

ALTER TABLE maille
    ADD COLUMN IF NOT EXISTS zone_secours_id     INTEGER REFERENCES zone_secours(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS secours_proche_nom  TEXT,
    ADD COLUMN IF NOT EXISTS distance_secours_m  DOUBLE PRECISION,
    ADD COLUMN IF NOT EXISTS niveau_desserte     VARCHAR(30);

CREATE INDEX IF NOT EXISTS idx_maille_zone_secours ON maille (zone_secours_id);

-- POI et infrastructures : pas de clé étrangère vers zone_secours
-- (sinon DELETE FROM zone_secours échoue à la 2e exécution)
ALTER TABLE equipement_poi
    ADD COLUMN IF NOT EXISTS commune_id      INTEGER REFERENCES commune(id),
    ADD COLUMN IF NOT EXISTS zone_secours_id INTEGER;
ALTER TABLE equipement_poi DROP CONSTRAINT IF EXISTS equipement_poi_zone_secours_id_fkey;

ALTER TABLE infrastructure_secours
    ADD COLUMN IF NOT EXISTS commune_id INTEGER REFERENCES commune(id);

-- 3. Zones de service des secours (Voronoï découpé sur l'emprise communale)
--    Remise à zéro sans TRUNCATE CASCADE (qui viderait maille)
UPDATE maille
SET zone_secours_id = NULL, secours_proche_nom = NULL,
    distance_secours_m = NULL, niveau_desserte = NULL
WHERE zone_secours_id IS NOT NULL;

UPDATE equipement_poi SET zone_secours_id = NULL WHERE zone_secours_id IS NOT NULL;

DELETE FROM zone_secours;

WITH emprise AS (
    SELECT ST_UnaryUnion(ST_Collect(geom)) AS geom FROM commune
),
voronoi AS (
    SELECT (ST_Dump(ST_VoronoiPolygons(ST_Collect(geom)))).geom AS poly_geom
    FROM infrastructure_secours
),
decoupe AS (
    SELECT s.fid, s.name, s.fclass, s.categorie,
           ST_Multi(ST_CollectionExtract(
               ST_MakeValid(ST_Intersection(v.poly_geom, e.geom)), 3)) AS geom
    FROM voronoi v
    CROSS JOIN emprise e
    JOIN infrastructure_secours s ON ST_Within(s.geom, v.poly_geom)
)
INSERT INTO zone_secours (secours_fid, nom_secours, fclass, categorie, geom)
SELECT DISTINCT ON (fid)
       fid,
       COALESCE(name, fclass, 'Secours #' || fid),
       fclass, categorie, geom
FROM decoupe
WHERE NOT ST_IsEmpty(geom)
ORDER BY fid;

CREATE INDEX IF NOT EXISTS idx_zone_secours_geom ON zone_secours USING GIST (geom);
ANALYZE zone_secours;

-- 4. Rattachement maille -> zone de secours
--    a) centroïde dans la zone
UPDATE maille m
SET zone_secours_id    = zs.id,
    secours_proche_nom = zs.nom_secours
FROM zone_secours zs
WHERE ST_Within(m.centroide, zs.geom);

--    b) repli : zone la plus proche (centroïde sur une frontière ou hors zone)
UPDATE maille m
SET zone_secours_id = (
    SELECT zs.id FROM zone_secours zs
    ORDER BY m.centroide <-> zs.geom
    LIMIT 1
)
WHERE m.zone_secours_id IS NULL;

UPDATE maille m
SET secours_proche_nom = zs.nom_secours
FROM zone_secours zs
WHERE zs.id = m.zone_secours_id
  AND m.secours_proche_nom IS NULL;

-- 5. Distance au poste de secours et niveau de desserte
UPDATE maille m
SET distance_secours_m = ROUND(ST_Distance(m.centroide, s.geom)::NUMERIC, 2),
    niveau_desserte = CASE
        WHEN ST_Distance(m.centroide, s.geom) <= 1000 THEN 'Très bien desservi (< 1 km)'
        WHEN ST_Distance(m.centroide, s.geom) <= 3000 THEN 'Desservi (1-3 km)'
        WHEN ST_Distance(m.centroide, s.geom) <= 5000 THEN 'Desserte moyenne (3-5 km)'
        ELSE 'Sous-desservi (> 5 km)'
    END
FROM zone_secours zs
JOIN infrastructure_secours s ON s.fid = zs.secours_fid
WHERE zs.id = m.zone_secours_id;

-- 6. Rattachement des entités (géocodage inverse) : POI et infrastructures
UPDATE equipement_poi e SET commune_id = c.id
FROM commune c WHERE ST_Within(e.geom, c.geom);

UPDATE equipement_poi e SET zone_secours_id = z.id
FROM zone_secours z WHERE ST_Within(e.geom, z.geom);

UPDATE infrastructure_secours i SET commune_id = c.id
FROM commune c WHERE ST_Within(i.geom, c.geom);

-- 7. Vue finale pour la diffusion (Question 3)
--    Un seul scénario AHP et un seul modèle de clustering (les plus récents),
--    évalués à la lecture : la vue fonctionne même si les CSV sont importés après.
DROP VIEW IF EXISTS v_maille_risque;
CREATE VIEW v_maille_risque AS
SELECT
    m.id, m.geom, m.centroide, m.taille_m,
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
                               AND s.calcul_id = (SELECT MAX(id) FROM calcul_ahp)
LEFT JOIN affectation_cluster a ON a.maille_id = m.id
                               AND a.modele_id = (SELECT MAX(id) FROM modele_clustering)
LEFT JOIN cluster_typologie ct  ON ct.id = a.cluster_id;

ANALYZE maille;
ANALYZE equipement_poi;
ANALYZE infrastructure_secours;

-- 8. Contrôles qualité
SELECT COUNT(*) AS total_mailles,
       COUNT(commune_id)      AS avec_commune,
       COUNT(zone_secours_id) AS avec_zone_secours,
       COUNT(niveau_desserte) AS avec_desserte
FROM maille;

SELECT niveau_desserte, COUNT(*) AS nb_mailles
FROM maille GROUP BY niveau_desserte ORDER BY nb_mailles DESC;