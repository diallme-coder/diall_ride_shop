// Print a simplified country boundary as SQL-ready WKT, for creating a service zone.
//   node scripts/country-boundary.js gin [toleranceDegrees=0.01]
// Source: the `world-countries` dataset (mledoze/countries, ODbL) via jsDelivr.
const iso3 = (process.argv[2] ?? 'gin').toLowerCase();
const tolerance = Number(process.argv[3] ?? 0.01); // ≈ 1.1 km

const res = await fetch(`https://cdn.jsdelivr.net/npm/world-countries@5.1.0/data/${iso3}.geo.json`);
if (!res.ok) throw new Error(`HTTP ${res.status}`);
const geometry = (await res.json()).features[0].geometry;
const rings = geometry.type === 'Polygon' ? [geometry.coordinates[0]] : geometry.coordinates.map((p) => p[0]);

/** Douglas–Peucker line simplification. */
function simplify(points, tol) {
  if (points.length < 3) return points;
  const [a, b] = [points[0], points[points.length - 1]];
  let max = 0;
  let index = 0;
  for (let i = 1; i < points.length - 1; i++) {
    const [x, y] = points[i];
    const dx = b[0] - a[0];
    const dy = b[1] - a[1];
    const d = Math.abs(dy * x - dx * y + b[0] * a[1] - b[1] * a[0]) / (Math.hypot(dx, dy) || 1e-12);
    if (d > max) {
      max = d;
      index = i;
    }
  }
  if (max <= tol) return [a, b];
  return simplify(points.slice(0, index + 1), tol).slice(0, -1).concat(simplify(points.slice(index), tol));
}

const simplified = rings
  .map((ring) => {
    const s = simplify(ring.slice(0, -1), tolerance).map(([x, y]) => [Math.round(x * 1e4) / 1e4, Math.round(y * 1e4) / 1e4]);
    s.push(s[0]);
    return s;
  })
  .filter((ring) => ring.length >= 4);

const wkt = `MULTIPOLYGON(${simplified.map((r) => `((${r.map(([x, y]) => `${x} ${y}`).join(', ')}))`).join(', ')})`;
console.log(`rings: ${rings.map((r) => r.length).join(',')} → ${simplified.map((r) => r.length).join(',')} points`);
console.log('WKT_BEGIN');
console.log(wkt);
console.log('WKT_END');
