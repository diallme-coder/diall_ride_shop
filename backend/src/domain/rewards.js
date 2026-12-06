// Loyalty points: earn on completed jobs, redeem against future fares.

export const TIERS = Object.freeze([
  { tier: 'bronze', minLifetime: 0, multiplier: 1 },
  { tier: 'silver', minLifetime: 500, multiplier: 1.25 },
  { tier: 'gold', minLifetime: 2000, multiplier: 1.5 },
  { tier: 'platinum', minLifetime: 5000, multiplier: 2 },
]);

export function tierFor(lifetimePoints) {
  let current = TIERS[0];
  for (const t of TIERS) if (lifetimePoints >= t.minLifetime) current = t;
  return current.tier;
}

export function nextTier(lifetimePoints) {
  const next = TIERS.find((t) => t.minLifetime > lifetimePoints);
  return next ? { tier: next.tier, pointsNeeded: next.minLifetime - lifetimePoints } : null;
}

/**
 * Points earned for a completed fare (minor units): one point per `minorPerPoint`
 * (1000 GNF by default), times the tier multiplier.
 */
export function pointsForFare(fare, { minorPerPoint = 1000, tier = 'bronze' } = {}) {
  const multiplier = TIERS.find((t) => t.tier === tier)?.multiplier ?? 1;
  return Math.floor(Math.floor(fare / minorPerPoint) * multiplier);
}

/**
 * How many points to burn against a fare. Never more than the balance, never more than the fare,
 * and nothing below the minimum redemption.
 */
export function redemption({ requestedPoints, balance, fareCents, centsPerPoint = 10, minRedeemPoints = 100 }) {
  if (!requestedPoints || requestedPoints < minRedeemPoints) return { points: 0, cents: 0 };
  const maxByFare = Math.floor(fareCents / centsPerPoint);
  const points = Math.min(requestedPoints, balance, maxByFare);
  if (points < minRedeemPoints) return { points: 0, cents: 0 };
  return { points, cents: points * centsPerPoint };
}
