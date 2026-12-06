import { test } from 'node:test';
import assert from 'node:assert/strict';
import { decodeOsmPlaceId, encodeOsmPlaceId, photonLabel, photonToSuggestion } from '../src/domain/osm.js';

test('OSM place ids round-trip coordinates and address', () => {
  const id = encodeOsmPlaceId(40.8521, -73.9147, '1821 Andrews Avenue, Bronx, NY 10453');
  assert.match(id, /^osm:/);
  assert.deepEqual(decodeOsmPlaceId(id), { lat: 40.8521, lng: -73.9147, address: '1821 Andrews Avenue, Bronx, NY 10453' });
  assert.equal(decodeOsmPlaceId('ChIJ-google-id'), null);
  assert.equal(decodeOsmPlaceId('osm:not-base64-json'), null);
});

test('street address label from Photon properties', () => {
  assert.equal(
    photonLabel({ housenumber: '1821', street: 'Andrews Avenue', city: 'New York', district: 'Bronx', state: 'New York', postcode: '10453' }),
    '1821 Andrews Avenue, New York, New York 10453',
  );
  assert.equal(photonLabel({ name: 'Brooklyn Bridge Park', city: 'New York', state: 'New York' }), 'Brooklyn Bridge Park, New York');
  assert.equal(photonLabel(undefined), '');
});

test('Photon feature becomes a suggestion that carries its coordinates', () => {
  const s = photonToSuggestion({
    geometry: { coordinates: [-73.9855, 40.758] },
    properties: { name: 'Times Square', street: 'Broadway', city: 'New York', state: 'New York' },
  });
  assert.equal(s.mainText, 'Times Square');
  assert.equal(s.secondaryText, 'Broadway, New York');
  assert.deepEqual(decodeOsmPlaceId(s.placeId), { lat: 40.758, lng: -73.9855, address: s.description });
});
