import { test } from 'node:test';
import assert from 'node:assert/strict';
import { rankCandidates, radiusForRound, eligibleVehicleClasses, missingDocuments } from '../src/domain/dispatch.js';

test('vehicle eligibility per job type', () => {
  assert.deepEqual(eligibleVehicleClasses('ride', 'comfort'), ['comfort']);
  assert.deepEqual(eligibleVehicleClasses('package', 'economy'), ['economy', 'comfort', 'xl', 'van']);
  assert.deepEqual(eligibleVehicleClasses('package', 'van'), ['van']);
  assert.ok(!eligibleVehicleClasses('food', 'bike').includes('van'));
});

test('a driver needs every required document approved', () => {
  assert.deepEqual(
    missingDocuments([
      { doc_type: 'drivers_license', status: 'approved' },
      { doc_type: 'insurance', status: 'pending' },
      { doc_type: 'profile_photo', status: 'approved' },
    ]),
    ['vehicle_registration', 'insurance'],
  );
});
import { evaluatePromo } from '../src/domain/promo.js';
import { estimateRoute, haversineMeters, isValidLatLng } from '../src/domain/geo.js';

test('dispatch ranks close, well-rated, reliable drivers first and drops far ones', () => {
  const ranked = rankCandidates(
    [
      { driverId: 'B', distanceM: 400, rating: 3.0, offersReceived: 10, offersAccepted: 2 },
      { driverId: 'A', distanceM: 500, rating: 4.8, offersReceived: 10, offersAccepted: 9 },
      { driverId: 'C', distanceM: 6000, rating: 5, offersReceived: 0, offersAccepted: 0 },
    ],
    { radiusM: 5000 },
  );
  assert.deepEqual(ranked.map((c) => c.driverId), ['A', 'B']);
});

test('search radius widens each round', () => {
  assert.equal(radiusForRound(5000, 1), 5000);
  assert.equal(radiusForRound(5000, 3), 10000);
});

const promo = {
  is_active: true, valid_from: '2020-01-01', valid_to: null, job_types: ['ride'],
  usage_limit: null, times_used: 0, per_user_limit: 1, min_order_cents: 1000,
  discount_type: 'percent', discount_value: 20, max_discount_cents: 500,
};

test('percent promo is capped', () => {
  assert.deepEqual(evaluatePromo(promo, { subtotalCents: 3000, jobType: 'ride' }), { ok: true, discountCents: 500 });
});

test('fixed promo never exceeds the order', () => {
  const fixed = { ...promo, discount_type: 'fixed', discount_value: 1000, max_discount_cents: null, min_order_cents: 0 };
  assert.deepEqual(evaluatePromo(fixed, { subtotalCents: 800, jobType: 'ride' }), { ok: true, discountCents: 800 });
});

test('promo rejections explain why', () => {
  assert.equal(evaluatePromo(promo, { subtotalCents: 3000, jobType: 'food' }).ok, false);
  assert.equal(evaluatePromo(promo, { subtotalCents: 500, jobType: 'ride', currency: 'USD' }).reason, 'Minimum order is $10.00');
  assert.equal(evaluatePromo(promo, { subtotalCents: 3000, jobType: 'ride', userUses: 1 }).ok, false);
  assert.equal(evaluatePromo({ ...promo, valid_to: '2021-01-01' }, { subtotalCents: 3000, jobType: 'ride' }).reason, 'This code has expired');
});

test('geo helpers', () => {
  const timesSquare = { lat: 40.758, lng: -73.9855 };
  const brooklynBridge = { lat: 40.7061, lng: -73.9969 };
  const d = haversineMeters(timesSquare, brooklynBridge);
  assert.ok(d > 5600 && d < 5900, `got ${d}`);
  const r = estimateRoute(timesSquare, brooklynBridge);
  assert.equal(r.distanceM, Math.round(d * 1.3));
  assert.ok(r.durationS > 0);
  assert.equal(isValidLatLng({ lat: 91, lng: 0 }), false);
  assert.equal(isValidLatLng({ lat: 40, lng: -73 }), true);
});
