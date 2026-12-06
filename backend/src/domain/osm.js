// OpenStreetMap (Photon) response shaping. Pure: no network, no dependencies.

// ---------------------------------------------------------------------------

/** Human address from a Photon (OpenStreetMap) feature. */
export function photonLabel(p = {}) {
  const street = [p.housenumber, p.street].filter(Boolean).join(' ');
  const main = p.name && p.name !== p.street ? p.name : street || p.name || '';
  const locality = p.city || p.district || p.locality || p.county || '';
  const parts = [main, main === street ? '' : street, locality, [p.state, p.postcode].filter(Boolean).join(' ')];
  return parts.filter(Boolean).filter((v, i, a) => a.indexOf(v) === i).join(', ');
}

/** OSM suggestions carry their coordinates in the id, so choosing one needs no second lookup. */
export function encodeOsmPlaceId(lat, lng, address) {
  return `osm:${Buffer.from(JSON.stringify([lat, lng, address])).toString('base64url')}`;
}

export function decodeOsmPlaceId(placeId) {
  if (!placeId.startsWith('osm:')) return null;
  try {
    const [lat, lng, address] = JSON.parse(Buffer.from(placeId.slice(4), 'base64url').toString('utf8'));
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
    return { lat, lng, address: String(address ?? '') };
  } catch {
    return null;
  }
}

export function photonToSuggestion(feature) {
  const [lng, lat] = feature.geometry?.coordinates ?? [];
  const p = feature.properties ?? {};
  const description = photonLabel(p);
  const street = [p.housenumber, p.street].filter(Boolean).join(' ');
  const mainText = p.name && p.name !== p.street ? p.name : street || description;
  return {
    placeId: encodeOsmPlaceId(lat, lng, description),
    description,
    mainText,
    secondaryText: description.startsWith(mainText) ? description.slice(mainText.length).replace(/^,\s*/, '') : description,
  };
}

