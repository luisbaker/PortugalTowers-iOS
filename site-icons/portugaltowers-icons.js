// Ícones do mapa do Portugal Towers, iguais aos da app iPhone (SitesMapView.swift).
//
// Cada função devolve o SVG em texto, pronto para um marcador:
//   <script src="portugaltowers-icons.js"></script> define window.PTIcons (towerPin, clusterPin, dotPin, …).
//
//   Leaflet:   L.marker(latlng, { icon: L.divIcon({ html: PTIcons.towerPin(["MEO","NOS"]), className: "", iconSize: [34, 34] }) })
//   MapLibre:  const el = document.createElement("div"); el.innerHTML = PTIcons.towerPin(["MEO"]);
//              new maplibregl.Marker({ element: el }).setLngLat(lnglat).addTo(map)
//
// Medidas em píxeis CSS, as mesmas que os pontos da app.

const OPERATOR_COLORS = {
  MEO: "#17337F",
  NOS: "#E06C1B",
  Vodafone: "#D6231F",
  DIGI: "#0F86B8",
};

const SHADOW = `<filter id="ptShadow" x="-30%" y="-30%" width="160%" height="160%">
<feDropShadow dx="0" dy="1" stdDeviation="1.25" flood-color="#000" flood-opacity="0.35"/></filter>`;

const color = (op) => OPERATOR_COLORS[op] ?? "#8E8E93";

// Fatia de anel de a0 a a1 graus (0 = 3 h, a crescer no sentido dos ponteiros, como no ecrã).
function arc(cx, cy, r, a0, a1) {
  const p = (a) => [cx + r * Math.cos((a * Math.PI) / 180), cy + r * Math.sin((a * Math.PI) / 180)];
  const [x0, y0] = p(a0), [x1, y1] = p(a1);
  return `M${x0.toFixed(2)},${y0.toFixed(2)} A${r},${r} 0 ${a1 - a0 > 180 ? 1 : 0} 1 ${x1.toFixed(2)},${y1.toFixed(2)}`;
}

// Anel por operador. Partilhadas: fatias iguais a começar às 9 h (metade de cima e de baixo com dois).
function ring(cx, cy, r, width, ops) {
  if (ops.length <= 1) {
    return `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${color(ops[0])}" stroke-width="${width}"/>`;
  }
  const step = 360 / ops.length;
  return ops.map((op, i) =>
    `<path d="${arc(cx, cy, r, 180 + i * step, 180 + (i + 1) * step)}" fill="none" stroke="${color(op)}" stroke-width="${width}"/>`
  ).join("");
}

// Torre treliçada com ondas de rádio, desenhada na caixa (x, y, w, h).
function towerGlyph(x, y, w, h) {
  const top = [x + w * 0.5, y + h * 0.30];
  const left = [x + w * 0.30, y + h];
  const right = [x + w * 0.70, y + h];
  const at = (t, from) => [top[0] + (from[0] - top[0]) * t, top[1] + (from[1] - top[1]) * t];
  const f = (p) => `${p[0].toFixed(2)},${p[1].toFixed(2)}`;
  let d = `M${f(left)} L${f(top)} L${f(right)}`;
  for (const t of [0.45, 0.75]) d += ` M${f(at(t, left))} L${f(at(t, right))}`;
  d += ` M${f(at(0.45, left))} L${f(at(0.75, right))} M${f(at(0.45, right))} L${f(at(0.75, left))}`;
  const c = [top[0], top[1] - h * 0.05];
  for (const [r, span] of [[w * 0.22, 40], [w * 0.38, 38]]) {
    d += ` ${arc(c[0], c[1], r, -span, span)} ${arc(c[0], c[1], r, 180 - span, 180 + span)}`;
  }
  const dot = `<circle cx="${top[0]}" cy="${(top[1] - h * 0.10 + w * 0.05).toFixed(2)}" r="${(w * 0.05).toFixed(2)}"/>`;
  return `<path d="${d}"/>${dot}`;
}

/** Antena: anel grosso na cor do operador, disco cinzento claro e a torre. 34 px (48 selecionada). */
function towerPin(operators, { selected = false } = {}) {
  const size = selected ? 48 : 34, ringW = selected ? 9 : 7, pad = 4, box = size + pad * 2, c = box / 2;
  const inner = size / 2 - ringW;
  const g = ringW + size * 0.12;
  const glyphStroke = selected ? 1.6 : 1.3;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${box}" height="${box}" viewBox="0 0 ${box} ${box}">
<defs>${SHADOW}<linearGradient id="ptDisc" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#F5F5F5"/><stop offset="1" stop-color="#D1D1D1"/></linearGradient></defs>
<g filter="url(#ptShadow)">${ring(c, c, size / 2 - ringW / 2, ringW, operators)}
<circle cx="${c}" cy="${c}" r="${inner}" fill="url(#ptDisc)" stroke="#fff" stroke-width="1.2"/></g>
<g fill="none" stroke="#616161" stroke-width="${glyphStroke}" stroke-linecap="round" stroke-linejoin="round">${towerGlyph(pad + g, pad + g, size - g * 2, size - g * 2)}</g>
</svg>`;
}

/** Bolha: número de antenas e um anel em que cada operador ocupa a sua parte. counts = { MEO: 120, NOS: 80, … } */
function clusterPin(counts) {
  const entries = Object.entries(counts).filter(([, n]) => n > 0);
  const total = Math.max(entries.reduce((s, [, n]) => s + n, 0), 1);
  const size = total < 10 ? 30 : total < 100 ? 36 : 42, ringW = 4.5, pad = 4, box = size + pad * 2, c = box / 2;
  const r = size / 2 - ringW / 2;
  let start = -90, arcs = "";
  if (entries.length === 1) {
    arcs = `<circle cx="${c}" cy="${c}" r="${r}" fill="none" stroke="${color(entries[0][0])}" stroke-width="${ringW}"/>`;
  } else {
    for (const [op, n] of entries) {
      const sweep = (360 * n) / total;
      arcs += `<path d="${arc(c, c, r, start, start + sweep)}" fill="none" stroke="${color(op)}" stroke-width="${ringW}"/>`;
      start += sweep;
    }
  }
  const label = total.toLocaleString("pt-PT");
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${box}" height="${box}" viewBox="0 0 ${box} ${box}">
<defs>${SHADOW}<radialGradient id="ptBubble" cx="40%" cy="35%" r="60%"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#DBDBDB"/></radialGradient></defs>
<g filter="url(#ptShadow)"><circle cx="${c}" cy="${c}" r="${size / 2 + 0.75}" fill="#fff"/>${arcs}
<circle cx="${c}" cy="${c}" r="${size / 2 - ringW}" fill="url(#ptBubble)"/></g>
<text x="${c}" y="${c}" dy="0.35em" text-anchor="middle" font-family="ui-rounded, 'SF Pro Rounded', system-ui, sans-serif" font-weight="700" font-size="${total < 100 ? 13 : 12}" fill="#333">${label}</text>
</svg>`;
}

/** Ponto pequeno (mapa a meia distância): disco na cor do operador, em fatias nas partilhadas, com a antena a branco. */
function dotPin(operators) {
  const size = 18, pad = 4, box = size + pad * 2, c = box / 2;
  const body = operators.length <= 1
    ? `<circle cx="${c}" cy="${c}" r="${size / 2}" fill="${color(operators[0])}"/>`
    : ring(c, c, size / 4, size / 2, operators);
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${box}" height="${box}" viewBox="0 0 ${box} ${box}">
<defs>${SHADOW}</defs>
<g filter="url(#ptShadow)">${body}<circle cx="${c}" cy="${c}" r="${size / 2}" fill="none" stroke="#fff" stroke-width="1.5"/></g>
<g fill="none" stroke="#fff" stroke-width="1.1" stroke-linecap="round" stroke-linejoin="round">${towerGlyph(c - 5, c - 5, 10, 10)}</g>
</svg>`;
}

/**
 * Setores (GET /api/setores): um traço na cor do operador, do mastro para o azimute, com ~200 m
 * (menos se alcance_m for mais curto) e um ponto branco na ponta. Tracejado quando medido = false.
 * Desenhar abaixo de ~3 km de altura do mapa (zoom MapLibre ≥ ~14).
 */
const SECTOR_LINE_METERS = 200;

function sectorTip(sector) {
  const length = Math.min(SECTOR_LINE_METERS, sector.alcance_m ?? SECTOR_LINE_METERS);
  const rad = (sector.azimute * Math.PI) / 180;
  const mLat = 111320, mLon = mLat * Math.max(Math.cos((sector.lat * Math.PI) / 180), 0.2);
  return [sector.lon + (length * Math.sin(rad)) / mLon, sector.lat + (length * Math.cos(rad)) / mLat];
}

/** GeoJSON com os traços (LineString) e as pontas (Point) para uma fonte MapLibre. */
function sectorsGeoJSON(sectors) {
  const features = [];
  for (const s of sectors) {
    const tip = sectorTip(s);
    const props = { color: color(s.operador), measured: !!s.medido };
    features.push({ type: "Feature", properties: props, geometry: { type: "LineString", coordinates: [[s.lon, s.lat], tip] } });
    features.push({ type: "Feature", properties: props, geometry: { type: "Point", coordinates: tip } });
  }
  return { type: "FeatureCollection", features };
}

/** Camadas MapLibre para a fonte de sectorsGeoJSON (adicionar antes dos marcadores). */
const SECTOR_LAYERS = (source) => [
  { id: "setores-medidos", type: "line", source, minzoom: 14, filter: ["all", ["==", "$type", "LineString"], ["==", "measured", true]],
    layout: { "line-cap": "round" }, paint: { "line-color": ["get", "color"], "line-width": 3.5 } },
  { id: "setores-estimados", type: "line", source, minzoom: 14, filter: ["all", ["==", "$type", "LineString"], ["==", "measured", false]],
    layout: { "line-cap": "round" }, paint: { "line-color": ["get", "color"], "line-width": 3.5, "line-dasharray": [1.7, 1.4] } },
  { id: "setores-pontas", type: "circle", source, minzoom: 14, filter: ["==", "$type", "Point"],
    paint: { "circle-radius": 4.5, "circle-color": "#fff", "circle-blur": 0.1 } },
];

/**
 * Antena com os setores num só marcador (quando não se quer uma camada GeoJSON).
 * sectors = resposta de /api/setores para este site: [{ operador, azimute, medido }, …].
 * length = comprimento dos traços em píxeis (no mapa da app são ~200 m; a zoom 16 dá ~55 px).
 * O marcador fica centrado no mastro: usar iconAnchor/offset no centro da caixa devolvida.
 */
function towerPinWithSectors(operators, sectors, { length = 55, selected = false } = {}) {
  const pin = towerPin(operators, { selected });
  const pinBox = Number(pin.match(/width="([\d.]+)"/)[1]);
  const box = Math.ceil(length * 2 + 12), c = box / 2;
  let lines = "", dots = "";
  for (const s of sectors) {
    const rad = (s.azimute * Math.PI) / 180;
    const x = c + length * Math.sin(rad), y = c - length * Math.cos(rad);
    const dash = s.medido ? "" : ` stroke-dasharray="6 5"`;
    lines += `<line x1="${c}" y1="${c}" x2="${x.toFixed(1)}" y2="${y.toFixed(1)}" stroke="${color(s.operador)}" stroke-width="3.5" stroke-linecap="round"${dash}/>`;
    dots += `<circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="4.5" fill="#fff"/>`;
  }
  const inner = pin.replace(/^<svg[^>]*>/, "").replace(/<\/svg>\s*$/, "");
  const off = (c - pinBox / 2).toFixed(1);
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${box}" height="${box}" viewBox="0 0 ${box} ${box}">
<defs>${SHADOW}</defs><g filter="url(#ptShadow)">${lines}${dots}</g>
<g transform="translate(${off} ${off})">${inner}</g>
</svg>`;
}

globalThis.PTIcons = { OPERATOR_COLORS, towerPin, towerPinWithSectors, clusterPin, dotPin, SECTOR_LINE_METERS, sectorTip, sectorsGeoJSON, SECTOR_LAYERS };
