/* =============================================================================
 * webmap/recommandations.js — Question 4 : couche de recommandations
 *
 * Ajoute à une carte MapLibre existante :
 *   - les couches des recommandations R1 à R5 (zones, points, tronçons) ;
 *   - un panneau latéral listant les recommandations dans l'ordre de priorité,
 *     avec indicateur, justification, case d'affichage et bouton « Zoomer » ;
 *   - une fenêtre d'information au clic sur chaque entité.
 *
 * Données : sorties de scripts/06_recommandations.py (EPSG:4326)
 *   donnees_traitees/recommandations/{reco_zones,reco_points,reco_lignes}.geojson
 *   donnees_traitees/recommandations/recommandations.json
 * Pour passer au service WFS (GeoServer), remplacer les URL GeoJSON par
 * .../ows?service=WFS&version=2.0.0&request=GetFeature&typeName=geoai:pub_reco_zone
 *   &outputFormat=application/json&srsName=EPSG:4326 (idem pour point et ligne).
 *
 * Utilisation :
 *   <script src="recommandations.js"></script>
 *   map.on('load', () => ajouterRecommandations(map, {
 *       donnees: '../donnees_traitees/recommandations/',
 *       panneau: document.getElementById('panneau-reco')
 *   }));
 * ========================================================================== */

(function (global) {
  'use strict';

  const COULEURS = {
    R1: '#c0392b', // poches bâties éloignées des secours
    R2: '#d35400', // établissements sensibles
    R3: '#7d3c98', // communes très prioritaires
    R4: '#1f3a93', // tronçons routiers exposés
    R5: '#117a65'  // fronts d'urbanisation à encadrer
  };

  // Couches MapLibre par recommandation (pour l'affichage et le masquage)
  const COUCHES = {
    R1: ['reco-r1-zone', 'reco-r1-contour', 'reco-r1-site'],
    R2: ['reco-r2-point'],
    R3: ['reco-r3-zone', 'reco-r3-contour'],
    R4: ['reco-r4-ligne'],
    R5: ['reco-r5-zone', 'reco-r5-contour']
  };

  const HORIZON_CLASSE = {
    'Immédiat': 'h-immediat', 'Court terme': 'h-court',
    'Moyen terme': 'h-moyen', 'Long terme': 'h-long'
  };

  const nf = (x, d = 0) => (x === null || x === undefined || x === '') ? '—'
    : Number(x).toLocaleString('fr-FR', { minimumFractionDigits: d, maximumFractionDigits: d });

  const esc = (s) => String(s ?? '').replace(/[&<>"']/g,
    (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  function ajouterCouches(map) {
    // Ordre d'empilement : communes (R3) dessous, puis R5, R1, routes, points
    map.addLayer({
      id: 'reco-r3-zone', type: 'fill', source: 'reco-zones',
      filter: ['==', ['get', 'code'], 'R3'],
      paint: { 'fill-color': COULEURS.R3, 'fill-opacity': 0.12 }
    });
    map.addLayer({
      id: 'reco-r3-contour', type: 'line', source: 'reco-zones',
      filter: ['==', ['get', 'code'], 'R3'],
      paint: { 'line-color': COULEURS.R3, 'line-width': 2, 'line-dasharray': [3, 2] }
    });
    map.addLayer({
      id: 'reco-r5-zone', type: 'fill', source: 'reco-zones',
      filter: ['==', ['get', 'code'], 'R5'],
      paint: { 'fill-color': COULEURS.R5, 'fill-opacity': 0.45 }
    });
    map.addLayer({
      id: 'reco-r5-contour', type: 'line', source: 'reco-zones',
      filter: ['==', ['get', 'code'], 'R5'],
      paint: { 'line-color': COULEURS.R5, 'line-width': 1 }
    });
    map.addLayer({
      id: 'reco-r1-zone', type: 'fill', source: 'reco-zones',
      filter: ['==', ['get', 'code'], 'R1'],
      paint: { 'fill-color': COULEURS.R1, 'fill-opacity': 0.5 }
    });
    map.addLayer({
      id: 'reco-r1-contour', type: 'line', source: 'reco-zones',
      filter: ['==', ['get', 'code'], 'R1'],
      paint: { 'line-color': COULEURS.R1, 'line-width': 1.5 }
    });
    map.addLayer({
      id: 'reco-r4-ligne', type: 'line', source: 'reco-lignes',
      layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: {
        'line-color': COULEURS.R4,
        'line-width': ['match', ['get', 'type_voie'],
          'motorway', 5, 'trunk', 4, 'primary', 3, 2]
      }
    });
    map.addLayer({
      id: 'reco-r2-point', type: 'circle', source: 'reco-points',
      filter: ['==', ['get', 'code'], 'R2'],
      paint: {
        'circle-radius': 5, 'circle-color': COULEURS.R2,
        'circle-stroke-color': '#fff', 'circle-stroke-width': 1.5
      }
    });
    map.addLayer({
      id: 'reco-r1-site', type: 'circle', source: 'reco-points',
      filter: ['==', ['get', 'code'], 'R1'],
      paint: {
        'circle-radius': 8, 'circle-color': '#fff',
        'circle-stroke-color': COULEURS.R1, 'circle-stroke-width': 4
      }
    });
  }

  function contenuPopup(p) {
    const lignes = [];
    const ajout = (libelle, valeur) => { if (valeur !== '—' && valeur !== '') lignes.push(
      `<tr><th>${esc(libelle)}</th><td>${esc(valeur)}</td></tr>`); };
    const titre = p.libelle || p.nom || p.nom_rue || '(sans nom)';
    if (p.commune && p.commune !== titre) ajout('Commune', p.commune);
    if (p.code === 'R1' && p.categorie === 'site_prepositionnement') {
      ajout('Bâti exposé', `${nf(p.detail && p.detail.bati_expose_m2)} m²`);
      ajout('Distance au secours', `${nf(p.distance_secours_m / 1000, 1)} km`);
    } else if (p.code === 'R1') {
      ajout('Surface', `${nf(p.surface_ha)} ha`);
      ajout('Bâti exposé', `${nf(p.bati_expose_m2)} m²`);
      ajout('Distance au secours', `${nf(p.distance_secours_m / 1000, 1)} km`);
      ajout('Score AHP moyen', nf(p.score_moyen, 3));
    } else if (p.code === 'R2') {
      ajout('Type OSM', p.fclass || '');
      ajout('Score AHP', nf(p.score_ahp, 3));
      ajout('Distance au secours', `${nf(p.distance_secours_m / 1000, 1)} km`);
    } else if (p.code === 'R3') {
      const d = p.detail || {};
      ajout('Rang communal', p.rang_local);
      ajout('Zones P1–P2', `${nf(d.pct_zones_elevees, 1)} %`);
      ajout('Risque élevé', `${nf(p.surface_ha)} ha`);
      ajout('Bâti exposé', `${nf(p.bati_expose_m2)} m²`);
      ajout('Habitants estimés', nf(p.population_est));
      ajout('Intervention type', d.intervention || '');
    } else if (p.code === 'R4') {
      ajout('Type de voie', p.type_voie || '');
      ajout('Longueur exposée', `${nf(p.longueur_exposee_m)} m`);
      ajout('Score AHP moyen', nf(p.score_moyen, 3));
    } else if (p.code === 'R5') {
      ajout('Surface', `${nf(p.surface_ha)} ha`);
      ajout('Score AHP moyen', nf(p.score_moyen, 3));
    }
    return `<div class="reco-popup">
      <div class="reco-popup-code" style="background:${COULEURS[p.code]}">${esc(p.code)} · n° ${esc(p.rang_local)}</div>
      <strong>${esc(titre)}</strong>
      <table>${lignes.join('')}</table></div>`;
  }

  function brancherPopups(map) {
    const toutes = Object.values(COUCHES).flat();
    map.on('click', (e) => {
      const f = map.queryRenderedFeatures(e.point, { layers: toutes })[0];
      if (!f) return;
      const p = { ...f.properties };
      // MapLibre sérialise les objets imbriqués en chaîne
      if (typeof p.detail === 'string') { try { p.detail = JSON.parse(p.detail); } catch (_) { p.detail = {}; } }
      new maplibregl.Popup({ maxWidth: '320px' }).setLngLat(e.lngLat).setHTML(contenuPopup(p)).addTo(map);
    });
    toutes.forEach((id) => {
      map.on('mouseenter', id, () => { map.getCanvas().style.cursor = 'pointer'; });
      map.on('mouseleave', id, () => { map.getCanvas().style.cursor = ''; });
    });
  }

  function emprise(geojsons, code) {
    let b = null;
    const etendre = (c) => {
      if (typeof c[0] === 'number') {
        b = b ? [Math.min(b[0], c[0]), Math.min(b[1], c[1]), Math.max(b[2], c[0]), Math.max(b[3], c[1])]
              : [c[0], c[1], c[0], c[1]];
      } else c.forEach(etendre);
    };
    geojsons.forEach((gj) => gj.features
      .filter((f) => f.properties.code === code && f.geometry)
      .forEach((f) => etendre(f.geometry.coordinates)));
    return b;
  }

  function construirePanneau(map, panneau, recos, geojsons) {
    panneau.classList.add('reco-panneau');
    panneau.innerHTML = `
      <h2>Recommandations priorisées</h2>
      <p class="reco-intro">Classées de la plus urgente (1) à la plus structurelle (5).
      Chiffres calculés par le pipeline à partir des résultats Geo-AI (AHP + GMM).</p>`;
    recos.forEach((r) => {
      const carte = document.createElement('div');
      carte.className = 'reco-carte';
      carte.style.borderLeftColor = COULEURS[r.code];
      const dec = r.unite === 'km' ? 1 : 0;
      carte.innerHTML = `
        <div class="reco-entete">
          <span class="reco-rang" style="background:${COULEURS[r.code]}">${r.rang}</span>
          <span class="reco-titre">${esc(r.titre)}</span>
        </div>
        <div class="reco-meta">
          <span class="reco-horizon ${HORIZON_CLASSE[r.horizon] || ''}">${esc(r.horizon)}</span>
          <span class="reco-cible">${esc(r.utilisateurs_cibles)}</span>
        </div>
        <div class="reco-indicateur"><strong>${nf(r.valeur_indicateur, dec)} ${esc(r.unite)}</strong>
          — ${esc(r.indicateur.toLowerCase())}</div>
        <details>
          <summary>Action, justification et seuil</summary>
          <p><b>Action.</b> ${esc(r.action)}</p>
          <p><b>Pourquoi.</b> ${esc(r.justification)}</p>
          <p><b>Seuil.</b> ${esc(r.seuil_declenchement)}.</p>
          <p class="reco-limites"><b>Limites.</b> ${esc(r.limites)}</p>
        </details>
        <div class="reco-actions">
          <label><input type="checkbox" checked> Afficher</label>
          <button type="button">Zoomer</button>
        </div>`;
      carte.querySelector('input').addEventListener('change', (e) => {
        const v = e.target.checked ? 'visible' : 'none';
        COUCHES[r.code].forEach((id) => map.setLayoutProperty(id, 'visibility', v));
      });
      carte.querySelector('button').addEventListener('click', () => {
        const b = emprise(geojsons, r.code);
        if (b) map.fitBounds([[b[0], b[1]], [b[2], b[3]]], { padding: 40, maxZoom: 14 });
      });
      panneau.appendChild(carte);
    });
  }

  async function ajouterRecommandations(map, options = {}) {
    const base = options.donnees || '../donnees_traitees/recommandations/';
    const urls = {
      zones: options.urlZones || base + 'reco_zones.geojson',
      points: options.urlPoints || base + 'reco_points.geojson',
      lignes: options.urlLignes || base + 'reco_lignes.geojson',
      recos: options.urlRecos || base + 'recommandations.json'
    };
    const charger = async (u) => {
      const rep = await fetch(u);
      if (!rep.ok) throw new Error(`Chargement impossible : ${u} (${rep.status})`);
      return rep.json();
    };
    const [zones, points, lignes, recos] = await Promise.all(
      [urls.zones, urls.points, urls.lignes, urls.recos].map(charger));

    map.addSource('reco-zones', { type: 'geojson', data: zones });
    map.addSource('reco-points', { type: 'geojson', data: points });
    map.addSource('reco-lignes', { type: 'geojson', data: lignes });
    ajouterCouches(map);
    brancherPopups(map);
    if (options.panneau) construirePanneau(map, options.panneau, recos, [zones, points, lignes]);
    return { zones, points, lignes, recos };
  }

  global.ajouterRecommandations = ajouterRecommandations;
  global.RECO_COULEURS = COULEURS;
})(window);
