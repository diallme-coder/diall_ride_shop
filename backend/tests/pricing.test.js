import { test } from 'node:test';
import assert from 'node:assert/strict';
import { quoteFare, computeSurge, foodTotals, driverPayout, clampSurge, ruleFromRow } from '../src/domain/pricing.js';

const economy = ruleFromRow({
  base_fare_cents: 250, per_km_cents: 110, per_minute_cents: 35,
  minimum_fare_cents: 800, booking_fee_cents: 250, surge_cap: '3.0',
});

test('metered fare: base + distance + time + booking fee', () => {
  const q = quoteFare({ rule: economy, distanceM: 10_000, durationS: 1200 });
  assert.equal(q.distanceCents, 1100);
  assert.equal(q.timeCents, 700);
  assert.equal(q.surgeMultiplier, 1);
  assert.equal(q.totalCents, 2300);
  assert.equal(q.minimumApplied, false);
});

test('surge multiplies the metered part only, not the booking fee', () => {
  const q = quoteFare({ rule: economy, distanceM: 10_000, durationS: 1200, surge: 1.5 });
  assert.equal(q.surgeCents, 1025);
  assert.equal(q.totalCents, 3325);
});

test('short trips pay the minimum fare', () => {
  const q = quoteFare({ rule: economy, distanceM: 500, durationS: 120 });
  assert.equal(q.minimumApplied, true);
  assert.equal(q.totalCents, 1050);
});

test('surge is capped and never below 1', () => {
  assert.equal(quoteFare({ rule: economy, distanceM: 10_000, durationS: 1200, surge: 5 }).surgeMultiplier, 3);
  assert.equal(clampSurge(0.4, 3), 1);
  assert.equal(clampSurge(Number.NaN, 3), 1);
});

test('negative distance is rejected', () => {
  assert.throws(() => quoteFare({ rule: economy, distanceM: -1, durationS: 10 }), RangeError);
});

test('computeSurge follows demand vs supply', () => {
  assert.equal(computeSurge({ openJobs: 0, onlineDrivers: 0, cap: 3 }), 1);
  assert.equal(computeSurge({ openJobs: 3, onlineDrivers: 3, cap: 3 }), 1);
  assert.equal(computeSurge({ openJobs: 6, onlineDrivers: 3, cap: 3 }), 1.5);
  assert.equal(computeSurge({ openJobs: 10, onlineDrivers: 0, cap: 3 }), 3);
  assert.equal(computeSurge({ openJobs: 100, onlineDrivers: 1, cap: 2 }), 2);
});

test('food totals with percentage service fee and floor', () => {
  const t = foodTotals({
    items: [{ unitPriceCents: 1200, quantity: 2 }, { unitPriceCents: 450, quantity: 1 }],
    deliveryFeeCents: 299, serviceFeeRate: 0.05, serviceFeeMinCents: 99,
  });
  assert.deepEqual(t, { subtotalCents: 2850, deliveryFeeCents: 299, serviceFeeCents: 143, totalCents: 3292 });
  const small = foodTotals({ items: [{ unitPriceCents: 500, quantity: 1 }], deliveryFeeCents: 299, serviceFeeRate: 0.05, serviceFeeMinCents: 99 });
  assert.equal(small.serviceFeeCents, 99);
  assert.equal(small.totalCents, 898);
});

test('food totals reject zero or fractional quantities', () => {
  assert.throws(() => foodTotals({ items: [{ unitPriceCents: 500, quantity: 0 }], deliveryFeeCents: 0, serviceFeeRate: 0 }), RangeError);
  assert.throws(() => foodTotals({ items: [{ unitPriceCents: 500, quantity: 1.5 }], deliveryFeeCents: 0, serviceFeeRate: 0 }), RangeError);
});

test('driver payout splits commission', () => {
  assert.deepEqual(driverPayout({ fareCents: 2300, commissionRate: 0.2 }), { grossCents: 2300, commissionCents: 460, netCents: 1840 });
});
