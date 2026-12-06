// Maps, called server-side so no key ships in the apps.
//
// With GOOGLE_MAPS_API_KEY: Google Routes API, Places API (New) and Geocoding API.
// Without it (or when Google fails): free OpenStreetMap services —
//   Photon (photon.komoot.io) for address search and reverse geocoding,
//   OSRM (router.project-osrm.org) for driving routes,
//   and finally an offline straight-line estimate, so booking never fails because of a provider.
// The public OSM servers are fine for a pilot; at scale, self-host Photon/OSRM or use Google.
import { config } from '../config.js';
import { estimateRoute } from '../domain/geo.js';
import { HttpError } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { decodeOsmPlaceId, photonLabel, photonToSuggestion } from '../domain/osm.js';

export { decodeOsmPlaceId, encodeOsmPlaceId, photonLabel, photonToSuggestion } from '../domain/osm.js';

const TIMEOUT_MS = 5000;
const USER_AGENT = 'SwiftRide/1.0 (+https://github.com/diallme-coder/diall_ride_shop)';
const PHOTON = process.env.PHOTON_URL || 'https://photon.komoot.io';
const OSRM = process.env.OSRM_URL || 'https://router.project-osrm.org';

// SwiftRide operates in Guinea only: searches stay inside the country and default to Conakry.
const REGION = (process.env.SERVICE_REGION || 'gn').toLowerCase();
const LANGUAGE = process.env.MAPS_LANGUAGE || 'fr';
const COUNTRY_BBOX = (process.env.SERVICE_BBOX || '-15.1,7.1,-7.6,12.7').split(',').map(Number); // minLon,minLat,maxLon,maxLat
const DEFAULT_NEAR = { lat: 9.5092, lng: -13.7122 }; // Kaloum, Conakry

async function fetchJson(url, init = {}) {
  const res = await fetch(url, {
    ...init,
    headers: { 'User-Agent': USER_AGENT, Accept: 'application/json', ...(init.headers ?? {}) },
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.error?.message ?? body.message ?? `HTTP ${res.status}`);
  return body;
}

// ---------------------------------------------------------------------------
// Routes
// ---------------------------------------------------------------------------
async function googleRoute(origin, destination) {
  const body = await fetchJson('https://routes.googleapis.com/directions/v2:computeRoutes', {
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
}

async function osrmRoute(origin, destination) {
  const url = `${OSRM}/route/v1/driving/${origin.lng},${origin.lat};${destination.lng},${destination.lat}?overview=full&geometries=polyline`;
  const body = await fetchJson(url);
  const route = body.routes?.[0];
  if (body.code !== 'Ok' || !route) throw new Error(`OSRM ${body.code ?? 'no route'}`);
  // OSRM has no live traffic: pad city driving time by 25%.
  return { distanceM: Math.round(route.distance), durationS: Math.round(route.duration * 1.25), polyline: route.geometry, source: 'osm' };
}

/** Driving route: Google → OpenStreetMap (OSRM) → offline estimate. */
export async function getRoute(origin, destination) {
  if (config.googleMapsKey) {
    try {
      return await googleRoute(origin, destination);
    } catch (err) {
      logger.warn({ err: err.message }, 'Google Routes failed; trying OSRM');
    }
  }
  try {
    return await osrmRoute(origin, destination);
  } catch (err) {
    logger.warn({ err: err.message }, 'OSRM failed; using estimate');
    return estimateRoute(origin, destination);
  }
}

// ---------------------------------------------------------------------------
// Address search
// ---------------------------------------------------------------------------
async function googleAutocomplete(input, near) {
  const body = await fetchJson('https://places.googleapis.com/v1/places:autocomplete', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': config.googleMapsKey },
    body: JSON.stringify({
      input,
      includedRegionCodes: [REGION],
      languageCode: LANGUAGE,
      regionCode: REGION,
      locationBias: { circle: { center: { latitude: (near ?? DEFAULT_NEAR).lat, longitude: (near ?? DEFAULT_NEAR).lng }, radius: 50000 } },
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

async function photonAutocomplete(input, near) {
  const url = new URL(`${PHOTON}/api/`);
  url.searchParams.set('q', input);
  url.searchParams.set('limit', '8');
  url.searchParams.set('lang', LANGUAGE);
  url.searchParams.set('bbox', COUNTRY_BBOX.join(','));
  url.searchParams.set('lat', String((near ?? DEFAULT_NEAR).lat));
  url.searchParams.set('lon', String((near ?? DEFAULT_NEAR).lng));
  const body = await fetchJson(url);
  return (body.features ?? []).filter((f) => f.geometry?.coordinates?.length === 2).map(photonToSuggestion);
}

/** Suggestions as the user types, biased towards where they are. */
export async function autocomplete(input, near) {
  if (config.googleMapsKey) {
    try {
      return await googleAutocomplete(input, near);
    } catch (err) {
      logger.warn({ err: err.message }, 'Google Places failed; trying Photon');
    }
  }
  try {
    return await photonAutocomplete(input, near);
  } catch (err) {
    logger.warn({ err: err.message }, 'Photon search failed');
    throw new HttpError(503, 'Address search is temporarily unavailable. Use your location or drop a pin on the map.');
  }
}

/** Coordinates and formatted address for a chosen suggestion. */
export async function placeDetails(placeId) {
  const osm = decodeOsmPlaceId(placeId);
  if (osm) return osm;
  if (!config.googleMapsKey) throw new HttpError(400, 'Unknown place');
  const body = await fetchJson(`https://places.googleapis.com/v1/places/${encodeURIComponent(placeId)}?languageCode=${LANGUAGE}`, {
    headers: { 'X-Goog-Api-Key': config.googleMapsKey, 'X-Goog-FieldMask': 'formattedAddress,location,displayName' },
    // languageCode keeps addresses in French, as written locally.
  });
  return { address: body.formattedAddress ?? body.displayName?.text ?? '', lat: body.location?.latitude, lng: body.location?.longitude };
}

/** Street address for a dropped pin or the device's GPS fix. */
export async function reverseGeocode({ lat, lng }) {
  const fallback = { address: `Pinned location (${lat.toFixed(5)}, ${lng.toFixed(5)})`, lat, lng };
  if (config.googleMapsKey) {
    try {
      const url = new URL('https://maps.googleapis.com/maps/api/geocode/json');
      url.searchParams.set('latlng', `${lat},${lng}`);
      url.searchParams.set('key', config.googleMapsKey);
      url.searchParams.set('language', LANGUAGE);
      const body = await fetchJson(url);
      const address = body.results?.[0]?.formatted_address;
      if (address) return { address, lat, lng };
    } catch (err) {
      logger.warn({ err: err.message }, 'Google Geocoding failed; trying Photon');
    }
  }
  try {
    const body = await fetchJson(`${PHOTON}/reverse?lat=${lat}&lon=${lng}&lang=${LANGUAGE}`);
    const address = photonLabel(body.features?.[0]?.properties);
    return address ? { address, lat, lng } : fallback;
  } catch (err) {
    logger.warn({ err: err.message }, 'Photon reverse failed');
    return fallback;
  }
}
