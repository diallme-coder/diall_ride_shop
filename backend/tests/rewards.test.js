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
  assert.equal(pointsForFare(25500), 25); // 25 500 GNF -> 25 points
  assert.equal(pointsForFare(25500, { tier: 'gold' }), 37);
  assert.equal(pointsForFare(999), 0);
  assert.equal(pointsForFare(2350, { minorPerPoint: 100 }), 23); // USD cents
});

test('redemption respects minimum, balance and fare', () => {
  assert.deepEqual(redemption({ requestedPoints: 50, balance: 1000, fareCents: 1000, centsPerPoint: 1 }), { points: 0, cents: 0 });
  assert.deepEqual(redemption({ requestedPoints: 500, balance: 300, fareCents: 1000, centsPerPoint: 1 }), { points: 300, cents: 300 });
  assert.deepEqual(redemption({ requestedPoints: 500, balance: 1000, fareCents: 250, centsPerPoint: 1 }), { points: 250, cents: 250 });
  assert.deepEqual(redemption({ requestedPoints: 150, balance: 1000, fareCents: 80, centsPerPoint: 1 }), { points: 0, cents: 0 });
});

test('money formats GNF without decimals and with grouped thousands', async () => {
  const { formatMoney, minorExponent } = await import('../src/domain/money.js');
  assert.equal(formatMoney(25000, 'GNF'), '25 000 GNF');
  assert.equal(formatMoney(1500000, 'GNF'), '1 500 000 GNF');
  assert.equal(formatMoney(1000, 'USD'), '$10.00');
  assert.equal(minorExponent('GNF'), 0);
  assert.equal(minorExponent('USD'), 2);
});

test('redeeming 100 points takes 1 000 GNF off', () => {
  assert.deepEqual(redemption({ requestedPoints: 100, balance: 500, fareCents: 30000 }), { points: 100, cents: 1000 });
});
