"""
Service de diffusion OGC (WMS / WFS / OGC API Features) pour le projet GeoAI Inondation Casablanca.
Expose les couches finales de `donnees_traitees/generalisation/carto_multi_echelle.gpkg`
et `donnees_traitees/casablanca_settat_clean/infrastructures_secours_clean.gpkg`
ainsi que la WebMap MapLibre sur http://localhost:9000/ .
"""
from __future__ import annotations

import io
import json
import math
import os
import threading
import time
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

for _v in ("PROJ_LIB", "PROJ_DATA"):
    os.environ.pop(_v, None)

import geopandas as gpd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.collections import LineCollection, PatchCollection
from matplotlib.patches import Polygon as MplPolygon
import numpy as np
import pandas as pd
from shapely.geometry import box

ROOT = Path(__file__).resolve().parent.parent
GPKG_PATH = ROOT / "donnees_traitees" / "generalisation" / "carto_multi_echelle.gpkg"
SECOURS_PATH = ROOT / "donnees_traitees" / "casablanca_settat_clean" / "infrastructures_secours_clean.gpkg"
WEBMAP_DIR = ROOT / "webmap"

# Palette cohérente avec la légende MapLibre (1 = Très critique/Faible -> 5 = Faible/Très élevé)
PRIORITY_COLORS = {
    1: "#b91c1c",  # Rouge foncé (Priorité 1 - Critique)
    2: "#ea580c",  # Orange (Priorité 2 - Élevée)
    3: "#eab308",  # Jaune (Priorité 3 - Modérée)
    4: "#22c55e",  # Vert (Priorité 4 - Faible)
    5: "#0284c7",  # Bleu (Priorité 5 - Très faible)
}
AHP_COLORS = {
    1: "#0284c7",
    2: "#22c55e",
    3: "#eab308",
    4: "#ea580c",
    5: "#b91c1c",
}

LAYER_SPECS = [
    {
        "id": "commune_metropolitaine_100k",
        "title": "Communes — Priorité Inondation (100k)",
        "source": "gpkg",
        "layer": "commune_metropolitaine_100k",
        "style_col": "priorite_cluster",
        "palette": "priority",
    },
    {
        "id": "zones_gmm_metropolitaine_100k",
        "title": "Zones de Risque GMM (100k)",
        "source": "gpkg",
        "layer": "zones_gmm_metropolitaine_100k",
        "style_col": "gmm_priorite",
        "palette": "priority",
    },
    {
        "id": "zones_ahp_metropolitaine_100k",
        "title": "Zones de Risque AHP (100k)",
        "source": "gpkg",
        "layer": "zones_ahp_metropolitaine_100k",
        "style_col": "classe_ahp",
        "palette": "ahp",
    },
    {
        "id": "cours_eau_metropolitaine_100k",
        "title": "Réseau Hydrographique — Oueds (100k)",
        "source": "gpkg",
        "layer": "cours_eau_metropolitaine_100k",
        "style_col": None,
        "palette": "water",
    },
    {
        "id": "infrastructures_secours",
        "title": "Infrastructures de Secours",
        "source": "secours",
        "layer": None,
        "style_col": None,
        "palette": "secours",
    },
]

DATA_CACHE: dict[str, dict] = {}


def load_layers() -> None:
    t0 = time.perf_counter()
    print("Chargement des couches OGC en mémoire (EPSG:4326 & EPSG:3857)...", flush=True)
    for spec in LAYER_SPECS:
        lid = spec["id"]
        if spec["source"] == "gpkg":
            gdf = gpd.read_file(GPKG_PATH, layer=spec["layer"])
        else:
            gdf = gpd.read_file(SECOURS_PATH)

        gdf_4326 = gdf.to_crs("EPSG:4326")
        gdf_3857 = gdf.to_crs("EPSG:3857")
        bounds = [float(x) for x in gdf_4326.total_bounds]
        geojson_str = gdf_4326.to_json(drop_id=True)
        DATA_CACHE[lid] = {
            "spec": spec,
            "gdf_4326": gdf_4326,
            "gdf_3857": gdf_3857,
            "bounds_4326": bounds,
            "count": len(gdf_4326),
            "geojson_bytes": geojson_str.encode("utf-8"),
        }
        print(f"  [OK] {lid:<34} ({len(gdf_4326):,} entités)", flush=True)
    print(f"Serveur prêt en {time.perf_counter() - t0:.2f} s.", flush=True)


def render_wms_png(layer_ids: list[str], bbox: tuple[float, float, float, float], width: int, height: int, srs: str) -> bytes:
    minx, miny, maxx, maxy = bbox
    fig = plt.figure(figsize=(width / 100.0, height / 100.0), dpi=100)
    ax = fig.add_axes([0, 0, 1, 1])
    ax.set_xlim(minx, maxx)
    ax.set_ylim(miny, maxy)
    ax.axis("off")
    fig.patch.set_alpha(0.0)
    ax.patch.set_alpha(0.0)

    clip_box = box(minx, miny, maxx, maxy)
    use_3857 = "3857" in srs or "900913" in srs

    for lid in layer_ids:
        entry = DATA_CACHE.get(lid)
        if not entry:
            continue
        gdf = entry["gdf_3857"] if use_3857 else entry["gdf_4326"]
        sub = gdf[gdf.intersects(clip_box)]
        if sub.empty:
            continue
        spec = entry["spec"]
        pal = spec["palette"]
        scol = spec["style_col"]

        if pal in ("priority", "ahp") and scol and scol in sub.columns:
            cmap = PRIORITY_COLORS if pal == "priority" else AHP_COLORS
            colors = [cmap.get(int(v) if pd.notna(v) else 0, "#94a3b8") for v in sub[scol]]
            sub.plot(ax=ax, color=colors, edgecolor="#1e293b", linewidth=0.35, alpha=0.65)
        elif pal == "water":
            sub.plot(ax=ax, color="#0ea5e9", linewidth=1.4, alpha=0.9)
        elif pal == "secours":
            sub.plot(ax=ax, color="#dc2626", edgecolor="white", markersize=36, zorder=5)

    buf = io.BytesIO()
    fig.savefig(buf, format="png", transparent=True, dpi=100)
    plt.close(fig)
    return buf.getvalue()


class OGCHandler(BaseHTTPRequestHandler):
    def log_message(self, format: str, *args) -> None:
        pass

    def _send(self, status: int, content_type: str, body: bytes) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self) -> None:
        self._send(HTTPStatus.NO_CONTENT, "text/plain", b"")

    def do_GET(self) -> None:
        parsed = urlparse(self.path)
        path = parsed.path
        qs = {k.lower(): v[0] for k, v in parse_qs(parsed.query).items()}

        # 1. Static WebMap
        if path in ("/", "/index.html"):
            index_file = WEBMAP_DIR / "index.html"
            if index_file.exists():
                self._send(200, "text/html; charset=utf-8", index_file.read_bytes())
                return
            self._send(404, "text/plain", b"webmap/index.html not found")
            return

        # 2. OGC API Features (compatible pg_featureserv)
        if path == "/collections":
            collections = [
                {
                    "id": lid,
                    "title": entry["spec"]["title"],
                    "extent": {"spatial": {"bbox": [entry["bounds_4326"]]}},
                    "itemCount": entry["count"],
                    "links": [
                        {"rel": "items", "type": "application/geo+json", "href": f"/collections/{lid}/items"}
                    ],
                }
                for lid, entry in DATA_CACHE.items()
            ]
            self._send(200, "application/json; charset=utf-8", json.dumps({"collections": collections}, ensure_ascii=False).encode("utf-8"))
            return

        if path.startswith("/collections/") and path.endswith("/items"):
            lid = path.split("/")[2]
            entry = DATA_CACHE.get(lid)
            if not entry:
                self._send(404, "application/json", json.dumps({"error": f"Collection '{lid}' not found"}).encode())
                return
            if "bbox" in qs or "limit" in qs:
                gdf = entry["gdf_4326"]
                if "bbox" in qs:
                    coords = [float(x) for x in qs["bbox"].split(",")]
                    if len(coords) == 4:
                        gdf = gdf[gdf.intersects(box(*coords))]
                if "limit" in qs:
                    gdf = gdf.head(int(qs["limit"]))
                body = gdf.to_json(drop_id=True).encode("utf-8")
            else:
                body = entry["geojson_bytes"]
            self._send(200, "application/geo+json; charset=utf-8", body)
            return

        # 3. OGC WFS
        if path == "/wfs":
            req = qs.get("request", "GetCapabilities").lower()
            if req == "getcapabilities":
                layers_xml = "\n".join(
                    f"""    <FeatureType>
      <Name>{lid}</Name>
      <Title>{entry['spec']['title']}</Title>
      <DefaultCRS>urn:ogc:def:crs:EPSG::4326</DefaultCRS>
      <ows:WGS84BoundingBox>
        <ows:LowerCorner>{entry['bounds_4326'][0]} {entry['bounds_4326'][1]}</ows:LowerCorner>
        <ows:UpperCorner>{entry['bounds_4326'][2]} {entry['bounds_4326'][3]}</ows:UpperCorner>
      </ows:WGS84BoundingBox>
    </FeatureType>"""
                    for lid, entry in DATA_CACHE.items()
                )
                xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<wfs:WFS_Capabilities version="2.0.0" xmlns:wfs="http://www.opengis.net/wfs/2.0" xmlns:ows="http://www.opengis.net/ows/1.1">
  <ows:ServiceIdentification>
    <ows:Title>GeoAI Inondation Casablanca — Service WFS</ows:Title>
    <ows:ServiceType>WFS</ows:ServiceType>
    <ows:ServiceTypeVersion>2.0.0</ows:ServiceTypeVersion>
  </ows:ServiceIdentification>
  <FeatureTypeList>
{layers_xml}
  </FeatureTypeList>
</wfs:WFS_Capabilities>"""
                self._send(200, "application/xml; charset=utf-8", xml.encode("utf-8"))
                return

            if req == "getfeature":
                tname = qs.get("typename") or qs.get("typenames", "")
                if ":" in tname:
                    tname = tname.split(":", 1)[1]
                entry = DATA_CACHE.get(tname)
                if not entry:
                    self._send(404, "application/json", json.dumps({"error": f"Unknown typeName '{tname}'"}).encode())
                    return
                self._send(200, "application/geo+json; charset=utf-8", entry["geojson_bytes"])
                return

        # 4. OGC WMS
        if path == "/wms":
            req = qs.get("request", "GetCapabilities").lower()
            if req == "getcapabilities":
                layers_xml = "\n".join(
                    f"""      <Layer queryable="1">
        <Name>{lid}</Name>
        <Title>{entry['spec']['title']}</Title>
        <CRS>EPSG:4326</CRS>
        <CRS>EPSG:3857</CRS>
      </Layer>"""
                    for lid, entry in DATA_CACHE.items()
                )
                xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<WMS_Capabilities version="1.3.0" xmlns="http://www.opengis.net/wms">
  <Service>
    <Name>WMS</Name>
    <Title>GeoAI Inondation Casablanca — Service WMS</Title>
  </Service>
  <Capability>
    <Request>
      <GetCapabilities><Format>text/xml</Format></GetCapabilities>
      <GetMap><Format>image/png</Format></GetMap>
    </Request>
    <Layer>
      <Title>Couches GeoAI Casablanca</Title>
{layers_xml}
    </Layer>
  </Capability>
</WMS_Capabilities>"""
                self._send(200, "application/xml; charset=utf-8", xml.encode("utf-8"))
                return

            if req == "getmap":
                layers = [x.strip() for x in qs.get("layers", "").split(",") if x.strip()]
                bbox_vals = [float(x) for x in qs.get("bbox", "-7.8,33.4,-7.3,33.7").split(",")]
                width = min(max(int(qs.get("width", 256)), 64), 2048)
                height = min(max(int(qs.get("height", 256)), 64), 2048)
                srs = qs.get("srs") or qs.get("crs", "EPSG:3857")
                png = render_wms_png(layers, tuple(bbox_vals), width, height, srs)
                self._send(200, "image/png", png)
                return

        self._send(404, "application/json", json.dumps({"error": "Endpoint not found", "path": path}).encode())


def main() -> None:
    load_layers()
    host = os.environ.get("OGC_HOST", "127.0.0.1")
    port = int(os.environ.get("OGC_PORT", "9000"))
    server = ThreadingHTTPServer((host, port), OGCHandler)
    print(f"\nService de diffusion OGC actif sur http://{host}:{port}/", flush=True)
    print(f"  - WebMap MapLibre      : http://{host}:{port}/", flush=True)
    print(f"  - OGC API Features     : http://{host}:{port}/collections", flush=True)
    print(f"  - WFS GetCapabilities  : http://{host}:{port}/wfs?service=WFS&request=GetCapabilities", flush=True)
    print(f"  - WMS GetCapabilities  : http://{host}:{port}/wms?service=WMS&request=GetCapabilities", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
