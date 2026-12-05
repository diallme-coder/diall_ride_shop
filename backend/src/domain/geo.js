const EARTH_RADIUS_M = 6_371_000;
const toRad = (deg) => (deg * Math.PI) / 180;

export function isValidLatLng(p) {
  return (
    p != null &&
    Number.isFinite(p.lat) && Number.isFinite(p.lng) &&
    p.lat >= -90 && p.lat <= 90 && p.lng >= -180 && p.lng <= 180
  );
}

/** Great-circle distance in metres. */
export function haversineMeters(a, b) {
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * Offline route estimate used when Google Maps is unavailable:
 * straight-line distance x 1.3 road factor, at an average city speed of 22 km/h.
 */
export function estimateRoute(origin, destination, { roadFactor = 1.3, avgSpeedKmh = 22 } = {}) {
  const distanceM = Math.round(haversineMeters(origin, destination) * roadFactor);
  const durationS = Math.round(distanceM / ((avgSpeedKmh * 1000) / 3600));
  return { distanceM, durationS, polyline: null, source: 'estimate' };
}
