import { one, pointSql, query } from '../db.js';
import { unprocessable } from '../lib/errors.js';
import { computeSurge, foodTotals, quoteFare, ruleFromRow } from '../domain/pricing.js';
import { getRoute } from './maps.js';
import { getSetting } from './settings.js';

export async function findZone(point, db) {
  // When zones overlap, the most specific one wins (Grand Conakry before Guinée).
  const zone = await one(
    `SELECT id, name, currency FROM service_zones
      WHERE is_active AND ST_Covers(area, ${pointSql(1, 2)})
      ORDER BY ST_Area(area) LIMIT 1`,
    [point.lat, point.lng],
    db,
  );
  if (!zone) throw unprocessable("SwiftRide doesn't operate in this area yet");
  return zone;
}

export async function rulesFor(zoneId, jobType, db) {
  const { rows } = await (db ?? { query }).query(
    `SELECT * FROM pricing_rules WHERE zone_id = $1 AND job_type = $2 AND is_active ORDER BY base_fare_cents`,
    [zoneId, jobType],
  );
  return rows;
}

/** Live surge for a zone: open requests vs idle online drivers inside it. */
export async function zoneSurge(zoneId, cap, db) {
  const row = await one(
    `SELECT
       (SELECT count(*) FROM jobs WHERE zone_id = $1 AND status IN ('searching', 'pending_merchant')) AS open_jobs,
       (SELECT count(*) FROM drivers d JOIN service_zones z ON z.id = $1
         WHERE d.is_online AND ST_Covers(z.area, d.current_location)
           AND NOT EXISTS (SELECT 1 FROM jobs a WHERE a.driver_id = d.user_id
                            AND a.status IN ('assigned', 'arriving', 'arrived', 'in_progress'))) AS idle_drivers`,
    [zoneId],
    db,
  );
  return computeSurge({ openJobs: row.open_jobs, onlineDrivers: row.idle_drivers, cap });
}

/** Approved, open merchant with its location — the pickup point of a food order. */
export async function merchantForOrder(merchantId, db) {
  const m = await one(
    `SELECT id, name, address, status, is_open, prep_time_min, commission_rate,
            ST_Y(location::geometry) AS lat, ST_X(location::geometry) AS lng
       FROM merchants WHERE id = $1`,
    [merchantId],
    db,
  );
  if (!m || m.status !== 'approved') throw unprocessable('This store is not available');
  if (!m.is_open) throw unprocessable(`${m.name} is closed right now`);
  return m;
}

/** Price the basket from the database, never from client-sent prices. */
export async function pricedItems(merchantId, items, db) {
  const ids = items.map((i) => i.menuItemId);
  const { rows } = await (db ?? { query }).query(
    `SELECT id, name, price_cents, is_available FROM menu_items WHERE merchant_id = $1 AND id = ANY($2::uuid[])`,
    [merchantId, ids],
  );
  const byId = new Map(rows.map((r) => [r.id, r]));
  return items.map((i) => {
    const row = byId.get(i.menuItemId);
    if (!row) throw unprocessable('An item in your basket is no longer on the menu');
    if (!row.is_available) throw unprocessable(`${row.name} is sold out`);
    return { menuItemId: row.id, name: row.name, unitPriceCents: row.price_cents, quantity: i.quantity, notes: i.notes ?? null };
  });
}

/**
 * Quote every available vehicle class (or one, if given).
 * Returns { zone, route, pickup, options: [{ vehicleClass, totalCents, breakdown }], food? }
 */
export async function buildQuotes({ type, pickup, dropoff, vehicleClass, merchantId, items }, db) {
  let origin = pickup;
  let merchant = null;
  if (type === 'food') {
    merchant = await merchantForOrder(merchantId, db);
    origin = { lat: merchant.lat, lng: merchant.lng, address: merchant.address };
  }
  const zone = await findZone(origin, db);
  await findZone(dropoff, db); // both ends must be in a served area
  const route = await getRoute(origin, dropoff);
  let rules = await rulesFor(zone.id, type, db);
  if (vehicleClass) rules = rules.filter((r) => r.vehicle_class === vehicleClass);
  if (rules.length === 0) throw unprocessable(`No ${vehicleClass ?? ''} ${type} service in ${zone.name}`.replace(/\s+/g, ' '));

  const basket = type === 'food' ? await pricedItems(merchantId, items, db) : null;
  const serviceFee = type === 'food' ? await getSetting('service_fee') : null;

  const options = [];
  for (const row of rules) {
    const rule = ruleFromRow(row);
    const surge = await zoneSurge(zone.id, rule.surgeCap, db);
    const fare = quoteFare({ rule, distanceM: route.distanceM, durationS: route.durationS, surge });
    if (type === 'food') {
      const totals = foodTotals({
        items: basket, deliveryFeeCents: fare.totalCents,
        serviceFeeRate: serviceFee.food_rate, serviceFeeMinCents: serviceFee.food_min_cents,
      });
      options.push({ vehicleClass: row.vehicle_class, totalCents: totals.totalCents, breakdown: { ...fare, ...totals } });
    } else {
      options.push({ vehicleClass: row.vehicle_class, totalCents: fare.totalCents, breakdown: fare });
    }
  }
  return {
    zone, route, currency: zone.currency, pickup: origin, dropoff, options,
    merchant: merchant && { id: merchant.id, name: merchant.name, prepTimeMin: merchant.prep_time_min },
    basket,
  };
}
