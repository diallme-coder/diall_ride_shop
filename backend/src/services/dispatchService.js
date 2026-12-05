import { one, pool, query, tx } from '../db.js';
import { conflict } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { eligibleVehicleClasses, radiusForRound, rankCandidates } from '../domain/dispatch.js';
import { assertTransition } from '../domain/jobStateMachine.js';
import { driverPayout } from '../domain/pricing.js';
import { getSetting } from './settings.js';
import { getJobRow, toJobDto } from './jobQueries.js';
import { emitToUser, publishJob } from '../realtime/bus.js';
import { transition } from './jobService.js';

const ACTIVE = `('assigned', 'arriving', 'arrived', 'in_progress')`;

/**
 * One dispatch round: find idle, approved drivers near the pickup, rank them, and send offers
 * to the best few. The sweeper starts the next round when every offer has expired or been declined.
 */
export async function startDispatch(jobId) {
  const settings = await getSetting('dispatch');
  const job = await one(
    `SELECT j.id, j.type, j.status, j.vehicle_class, j.pickup_address, j.dropoff_address,
            j.distance_m, j.duration_s, j.fare_estimate_cents, j.currency, fo.delivery_fee_cents,
            (SELECT count(*) FROM job_events e WHERE e.job_id = j.id AND e.status = 'dispatch_round') AS rounds
       FROM jobs j LEFT JOIN food_orders fo ON fo.job_id = j.id
      WHERE j.id = $1`,
    [jobId],
  );
  if (!job || job.status !== 'searching') return { offered: 0 };

  const round = job.rounds + 1;
  if (round > settings.max_rounds) {
    await transition(jobId, 'cancelled', { id: null, kind: 'system' }, { reason: 'No drivers available nearby right now' });
    return { offered: 0, cancelled: true };
  }

  const radiusM = radiusForRound(settings.search_radius_m, round);
  const { rows } = await query(
    `SELECT d.user_id AS driver_id, ST_Distance(d.current_location, j.pickup_location)::int AS distance_m,
            d.rating_avg AS rating, d.offers_received, d.offers_accepted
       FROM jobs j
       JOIN drivers d ON d.is_online AND d.verification_status = 'approved'
                     AND d.last_seen_at > now() - interval '2 minutes'
                     AND ST_DWithin(d.current_location, j.pickup_location, $2)
       JOIN vehicles v ON v.driver_id = d.user_id AND v.is_active AND v.vehicle_class = ANY($3::vehicle_class[])
      WHERE j.id = $1
        AND d.user_id <> j.customer_id
        AND NOT EXISTS (SELECT 1 FROM jobs a WHERE a.driver_id = d.user_id AND a.status IN ${ACTIVE})
        AND NOT EXISTS (SELECT 1 FROM dispatch_offers o WHERE o.job_id = j.id AND o.driver_id = d.user_id)
        AND NOT EXISTS (SELECT 1 FROM dispatch_offers p WHERE p.driver_id = d.user_id
                         AND p.response = 'pending' AND p.expires_at > now())
      ORDER BY d.current_location <-> j.pickup_location
      LIMIT 25`,
    [jobId, radiusM, eligibleVehicleClasses(job.type, job.vehicle_class)],
  );

  const ranked = rankCandidates(
    rows.map((r) => ({
      driverId: r.driver_id, distanceM: r.distance_m, rating: r.rating,
      offersReceived: r.offers_received, offersAccepted: r.offers_accepted,
    })),
    { radiusM },
  ).slice(0, settings.batch_size);

  const commission = await getSetting('commission');
  const isFood = job.type === 'food';
  const earnings = driverPayout({
    fareCents: isFood ? job.delivery_fee_cents : job.fare_estimate_cents,
    commissionRate: isFood ? commission.food_delivery : commission[job.type],
  }).netCents;

  const offers = await tx(async (db) => {
    const created = [];
    for (const c of ranked) {
      const offer = await one(
        `INSERT INTO dispatch_offers (job_id, driver_id, distance_m, expires_at)
         VALUES ($1, $2, $3, now() + make_interval(secs => $4))
         ON CONFLICT (job_id, driver_id) DO NOTHING
         RETURNING id, expires_at`,
        [jobId, c.driverId, c.distanceM, settings.offer_timeout_s],
        db,
      );
      if (!offer) continue;
      await db.query('UPDATE drivers SET offers_received = offers_received + 1 WHERE user_id = $1', [c.driverId]);
      created.push({ ...offer, driverId: c.driverId, distanceM: c.distanceM });
    }
    await db.query(
      `INSERT INTO job_events (job_id, status, data) VALUES ($1, 'dispatch_round', $2)`,
      [jobId, { round, radiusM, candidates: rows.length, offered: created.length }],
    );
    return created;
  });

  for (const o of offers) {
    emitToUser(o.driverId, 'job:offer', {
      offerId: o.id, jobId, type: job.type, vehicleClass: job.vehicle_class,
      pickupAddress: job.pickup_address, dropoffAddress: job.dropoff_address,
      distanceToPickupM: o.distanceM, tripDistanceM: job.distance_m, tripDurationS: job.duration_s,
      estimatedEarningsCents: earnings, currency: job.currency, expiresAt: o.expires_at,
    });
  }
  return { offered: offers.length, round };
}

export async function pendingOffers(driverId) {
  const { rows } = await query(
    `SELECT o.id AS offer_id, o.expires_at, o.distance_m, j.id AS job_id, j.type, j.vehicle_class,
            j.pickup_address, j.dropoff_address, j.distance_m AS trip_distance_m, j.duration_s, j.currency,
            j.fare_estimate_cents
       FROM dispatch_offers o JOIN jobs j ON j.id = o.job_id
      WHERE o.driver_id = $1 AND o.response = 'pending' AND o.expires_at > now()
      ORDER BY o.offered_at DESC`,
    [driverId],
  );
  return rows;
}

/** First driver to accept wins; the row lock on the job makes this race-safe. */
export async function acceptOffer(offerId, driverId) {
  const { jobId, others } = await tx(async (db) => {
    const offer = await one('SELECT * FROM dispatch_offers WHERE id = $1 AND driver_id = $2 FOR UPDATE', [offerId, driverId], db);
    if (!offer || offer.response !== 'pending' || new Date(offer.expires_at) <= new Date()) {
      throw conflict('This request is no longer available');
    }
    const job = await one('SELECT id, status FROM jobs WHERE id = $1 FOR UPDATE', [offer.job_id], db);
    if (job.status !== 'searching') throw conflict('Another driver already took this request');
    assertTransition(job.status, 'assigned', 'driver');
    const busy = await one(`SELECT 1 FROM jobs WHERE driver_id = $1 AND status IN ${ACTIVE}`, [driverId], db);
    if (busy) throw conflict('Finish your current job before accepting another');

    await db.query(`UPDATE jobs SET driver_id = $2, status = 'assigned', assigned_at = now() WHERE id = $1`, [job.id, driverId]);
    await db.query(`UPDATE dispatch_offers SET response = 'accepted', responded_at = now() WHERE id = $1`, [offerId]);
    const { rows: closed } = await db.query(
      `UPDATE dispatch_offers SET response = 'expired', responded_at = now()
        WHERE job_id = $1 AND response = 'pending' RETURNING id, driver_id`,
      [job.id],
    );
    await db.query('UPDATE drivers SET offers_accepted = offers_accepted + 1 WHERE user_id = $1', [driverId]);
    await db.query(
      `INSERT INTO job_events (job_id, status, actor_id, data) VALUES ($1, 'assigned', $2, $3)`,
      [job.id, driverId, { from: 'searching', by: 'driver', offerId }],
    );
    return { jobId: job.id, others: closed };
  });

  for (const o of others) emitToUser(o.driver_id, 'job:offer_closed', { offerId: o.id, jobId, reason: 'taken' });
  const row = await getJobRow(jobId);
  publishJob(row);
  return toJobDto(row, 'driver');
}

export async function declineOffer(offerId, driverId) {
  const offer = await one(
    `UPDATE dispatch_offers SET response = 'declined', responded_at = now()
      WHERE id = $1 AND driver_id = $2 AND response = 'pending' RETURNING job_id`,
    [offerId, driverId],
  );
  if (!offer) return;
  const remaining = await one(
    `SELECT count(*) AS n FROM dispatch_offers WHERE job_id = $1 AND response = 'pending' AND expires_at > now()`,
    [offer.job_id],
  );
  if (remaining.n === 0) await startDispatch(offer.job_id);
}

// ---------------------------------------------------------------------------
// Sweeper: expires offers, starts the next round, takes stale drivers offline.
// Guarded by an advisory lock so only one API instance sweeps at a time.
// ---------------------------------------------------------------------------
const SWEEP_LOCK = 727001;
let timer = null;

export async function sweep() {
  const client = await pool.connect();
  try {
    const { rows: [{ locked }] } = await client.query('SELECT pg_try_advisory_lock($1) AS locked', [SWEEP_LOCK]);
    if (!locked) return;
    try {
      const settings = await getSetting('dispatch');
      const { rows: expired } = await client.query(
        `UPDATE dispatch_offers SET response = 'expired', responded_at = now()
          WHERE response = 'pending' AND expires_at < now() RETURNING id, driver_id, job_id`,
      );
      for (const e of expired) emitToUser(e.driver_id, 'job:offer_closed', { offerId: e.id, jobId: e.job_id, reason: 'expired' });

      await client.query(
        `UPDATE drivers SET is_online = false
          WHERE is_online AND last_seen_at < now() - interval '10 minutes'
            AND NOT EXISTS (SELECT 1 FROM jobs a WHERE a.driver_id = drivers.user_id AND a.status IN ${ACTIVE})`,
      );

      const { rows: due } = await client.query(
        `SELECT j.id FROM jobs j
          WHERE j.status = 'searching'
            AND NOT EXISTS (SELECT 1 FROM dispatch_offers o WHERE o.job_id = j.id AND o.response = 'pending')
            AND coalesce((SELECT max(e.created_at) FROM job_events e WHERE e.job_id = j.id AND e.status = 'dispatch_round'),
                         'epoch'::timestamptz) < now() - make_interval(secs => $1)
          LIMIT 50`,
        [settings.offer_timeout_s],
      );
      for (const { id } of due) {
        await startDispatch(id).catch((err) => logger.error({ err, jobId: id }, 'redispatch failed'));
      }
    } finally {
      await client.query('SELECT pg_advisory_unlock($1)', [SWEEP_LOCK]);
    }
  } finally {
    client.release();
  }
}

export function startDispatchSweeper(intervalMs = 5000) {
  timer = setInterval(() => sweep().catch((err) => logger.error({ err }, 'dispatch sweep failed')), intervalMs);
  timer.unref();
}

export function stopDispatchSweeper() {
  if (timer) clearInterval(timer);
}
