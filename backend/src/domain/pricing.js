// Pure fare maths. All money is integer cents.

/** Map a pricing_rules row (snake_case) to the shape used here. */
export function ruleFromRow(row) {
  return {
    baseFareCents: row.base_fare_cents,
    perKmCents: row.per_km_cents,
    perMinuteCents: row.per_minute_cents,
    minimumFareCents: row.minimum_fare_cents,
    bookingFeeCents: row.booking_fee_cents,
    surgeCap: Number(row.surge_cap),
  };
}

/** Round to one decimal and keep within [1, cap]. */
export function clampSurge(surge, cap) {
  const s = Math.round(Number(surge) * 10) / 10;
  if (!Number.isFinite(s) || s < 1) return 1;
  return Math.min(s, cap);
}

/**
 * Demand/supply surge: no surge until open requests outnumber online drivers,
 * then +0.5x per extra request-per-driver, capped.
 */
export function computeSurge({ openJobs, onlineDrivers, cap }) {
  if (openJobs <= 0) return 1;
  if (onlineDrivers <= 0) return clampSurge(cap, cap);
  const ratio = openJobs / onlineDrivers;
  if (ratio <= 1) return 1;
  return clampSurge(1 + (ratio - 1) * 0.5, cap);
}

/** Metered fare for a ride / package / food-delivery leg. */
export function quoteFare({ rule, distanceM, durationS, surge = 1 }) {
  if (distanceM < 0 || durationS < 0) throw new RangeError('distance and duration must be >= 0');
  const distanceCents = Math.round((distanceM / 1000) * rule.perKmCents);
  const timeCents = Math.round((durationS / 60) * rule.perMinuteCents);
  const metered = rule.baseFareCents + distanceCents + timeCents;
  const surgeMultiplier = clampSurge(surge, rule.surgeCap);
  const surged = Math.round(metered * surgeMultiplier);
  const fareCents = Math.max(surged, rule.minimumFareCents);
  return {
    baseFareCents: rule.baseFareCents,
    distanceCents,
    timeCents,
    surgeMultiplier,
    surgeCents: surged - metered,
    minimumApplied: fareCents > surged,
    bookingFeeCents: rule.bookingFeeCents,
    totalCents: fareCents + rule.bookingFeeCents,
  };
}

/** Food basket totals: items + delivery fee + percentage service fee (with a floor). */
export function foodTotals({ items, deliveryFeeCents, serviceFeeRate, serviceFeeMinCents = 0 }) {
  const subtotalCents = items.reduce((sum, i) => {
    if (!Number.isInteger(i.quantity) || i.quantity < 1) throw new RangeError('quantity must be a positive integer');
    return sum + i.unitPriceCents * i.quantity;
  }, 0);
  const serviceFeeCents = subtotalCents === 0 ? 0 : Math.max(Math.round(subtotalCents * serviceFeeRate), serviceFeeMinCents);
  return {
    subtotalCents,
    deliveryFeeCents,
    serviceFeeCents,
    totalCents: subtotalCents + deliveryFeeCents + serviceFeeCents,
  };
}

/** Split a completed job's fare between platform and driver. */
export function driverPayout({ fareCents, commissionRate }) {
  const commissionCents = Math.round(fareCents * commissionRate);
  return { grossCents: fareCents, commissionCents, netCents: fareCents - commissionCents };
}
