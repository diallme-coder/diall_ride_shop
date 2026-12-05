// Google Maps Platform, called server-side so the key never ships in the apps.
// Uses the current APIs: Routes API (computeRoutes), Places API (New) and the Geocoding API.
// Enable those three on the Google Cloud project that owns GOOGLE_MAPS_API_KEY.
import { config } from '../config.js';
import { estimateRoute } from '../domain/geo.js';
import { HttpError } from '../lib/errors.js';
import { logger } from '../lib/logger.js';

const TIMEOUT_MS = 4000;

function requireKey() {
  if (!config.googleMapsKey) throw new HttpError(503, 'Address search is not configured yet (GOOGLE_MAPS_API_KEY)');
  return config.googleMapsKey;
}

async function googleFetch(url, init = {}) {
  const res = await fetch(url, { ...init, signal: AbortSignal.timeout(TIMEOUT_MS) });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.error?.message ?? `Google API HTTP ${res.status}`);
  return body;
}

/**
 * Traffic-aware driving route. Falls back to an offline estimate when no key is set or Google
 * is unreachable, so booking never fails because of the maps provider.
 */
export async function getRoute(origin, destination) {
  if (!config.googleMapsKey) return estimateRoute(origin, destination);
  try {
    const body = await googleFetch('https://routes.googleapis.com/directions/v2:computeRoutes', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': config.googleMapsKey,
        'X-Goog-FieldMask': 'routes.duration,routes.distanceMeters,routes.polyline.encodedPolyline',
      },
      body: JSON.stringify({
        origin: { location: { latLng: { latitude: origin.lat, longitude: origin.lng } } },
        destination: { location: { latLng: { latitude: destination.lat, longitude: destination.lng } } },
        travelMode: 'DRIVE',
        routingPreference: 'TRAFFIC_AWARE',
      }),
    });
    const route = body.routes?.[0];
    if (!route) throw new Error('No route found');
    return {
      distanceM: route.distanceMeters ?? 0,
      durationS: Number.parseInt(String(route.duration ?? '0s'), 10),
      polyline: route.polyline?.encodedPolyline ?? null,
      source: 'google',
    };
  } catch (err) {
    logger.warn({ err: err.message }, 'Google Routes failed; using estimate');
    return estimateRoute(origin, destination);
  }
}

/** Address suggestions as the user types, biased towards where they are. */
export async function autocomplete(input, near) {
  const key = requireKey();
  const body = await googleFetch('https://places.googleapis.com/v1/places:autocomplete', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': key },
    body: JSON.stringify({
      input,
      ...(near ? { locationBias: { circle: { center: { latitude: near.lat, longitude: near.lng }, radius: 30000 } } } : {}),
    }),
  });
  return (body.suggestions ?? [])
    .map((s) => s.placePrediction)
    .filter(Boolean)
    .map((p) => ({
      placeId: p.placeId,
      description: p.text?.text ?? '',
      mainText: p.structuredFormat?.mainText?.text ?? p.text?.text ?? '',
      secondaryText: p.structuredFormat?.secondaryText?.text ?? '',
    }));
}

/** Coordinates and formatted address for a chosen suggestion. */
export async function placeDetails(placeId) {
  const key = requireKey();
  const body = await googleFetch(`https://places.googleapis.com/v1/places/${encodeURIComponent(placeId)}`, {
    headers: { 'X-Goog-Api-Key': key, 'X-Goog-FieldMask': 'formattedAddress,location,displayName' },
  });
  return {
    address: body.formattedAddress ?? body.displayName?.text ?? '',
    lat: body.location?.latitude,
    lng: body.location?.longitude,
  };
}

/** Street address for a dropped pin or the device's GPS fix. */
export async function reverseGeocode({ lat, lng }) {
  const key = requireKey();
  const url = new URL('https://maps.googleapis.com/maps/api/geocode/json');
  url.searchParams.set('latlng', `${lat},${lng}`);
  url.searchParams.set('key', key);
  const body = await googleFetch(url);
  return { address: body.results?.[0]?.formatted_address ?? `${lat.toFixed(5)}, ${lng.toFixed(5)}`, lat, lng };
}
