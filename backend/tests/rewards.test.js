import { test } from 'node:test';
import assert from 'node:assert/strict';
import { tierFor, nextTier, pointsForFare, redemption } from '../src/domain/rewards.js';

test('tiers by lifetime points', () => {
  assert.equal(tierFor(0), 'bronze');
  assert.equal(tierFor(499), 'bronze');
  assert.equal(tierFor(500), 'silver');
  assert.equal(tierFor(2000), 'gold');
  assert.equal(tierFor(5000), 'platinum');
  assert.deepEqual(nextTier(450), { tier: 'silver', pointsNeeded: 50 });
  assert.equal(nextTier(9000), null);
});

test('points per whole dollar with tier multiplier', () => {
  assert.equal(pointsForFare(2350), 23);
  assert.equal(pointsForFare(2350, { tier: 'gold' }), 34);
  assert.equal(pointsForFare(99), 0);
});

test('redemption respects minimum, balance and fare', () => {
  assert.deepEqual(redemption({ requestedPoints: 50, balance: 1000, fareCents: 1000 }), { points: 0, cents: 0 });
  assert.deepEqual(redemption({ requestedPoints: 500, balance: 300, fareCents: 1000 }), { points: 300, cents: 300 });
  assert.deepEqual(redemption({ requestedPoints: 500, balance: 1000, fareCents: 250 }), { points: 250, cents: 250 });
  assert.deepEqual(redemption({ requestedPoints: 150, balance: 1000, fareCents: 80 }), { points: 0, cents: 0 });
});
