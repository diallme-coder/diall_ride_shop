import { randomInt } from 'node:crypto';
import { one, pointSql, tx } from '../db.js';
import { conflict, forbidden, notFound, unprocessable } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { assertTransition, initialStatus, STATUS_TIMESTAMP } from '../domain/jobStateMachine.js';
import { evaluatePromo } from '../domain/promo.js';
import { pointsForFare, redemption, tierFor } from '../domain/rewards.js';
import { driverPayout } from '../domain/pricing.js';
import { buildQuotes } from './pricingService.js';
import { getSetting } from './settings.js';
import { getJobRow, toJobDto } from './jobQueries.js';
import { emitToUser, publishJob } from '../realtime/bus.js';
import { startDispatch } from './dispatchService.js';

const deliveryPin = () => String(randomInt(0, 10_000)).padStart(4, '0');

/**
 * Create a ride, food order or package delivery for `user`.
 * Prices are recomputed server-side; the client's quote is never trusted.
 */
export async function createJob(user, input) {
  const { type, dropoff, paymentMethod = 'cash', promoCode, usePoints, notes } = input;
  const quote = await buildQuotes({
    type, pickup: input.pickup, dropoff, vehicleClass: input.vehicleClass,
    merchantId: input.food?.merchantId, items: input.food?.items,
  });
  const option = quote.options[0];

  const jobId = await tx(async (db) => {
    let discountCents = 0;
    let promoId = null;
    if (promoCode) {
      const promo = await one('SELECT * FROM promo_codes WHERE upper(code) = upper($1) FOR UPDATE', [promoCode], db);
      const uses = promo
        ? (await one('SELECT count(*) AS n FROM promo_redemptions WHERE promo_id = $1 AND user_id = $2', [promo.id, user.id], db)).n
        : 0;
      const base = type === 'food' ? option.breakdown.subtotalCents : option.totalCents;
      const result = evaluatePromo(promo, { subtotalCents: base, jobType: type, userUses: uses, currency: quote.currency });
      if (!result.ok) throw unprocessable(result.reason);
      discountCents = result.discountCents;
      promoId = promo.id;
    }

    let pointsRedeemed = 0;
    if (usePoints) {
      const rewards = await getSetting('rewards');
      const account = await one('SELECT points_balance FROM reward_accounts WHERE user_id = $1 FOR UPDATE', [user.id], db);
      const r = redemption({
        requestedPoints: usePoints, balance: account?.points_balance ?? 0,
        fareCents: option.totalCents - discountCents,
        centsPerPoint: rewards.minor_per_point_redeemed, minRedeemPoints: rewards.min_redeem_points,
      });
      pointsRedeemed = r.points;
      discountCents += r.cents;
    }

    const job = await one(
      `INSERT INTO jobs (type, status, customer_id, merchant_id, zone_id, vehicle_class,
                         pickup_address, pickup_location, dropoff_address, dropoff_location,
                         distance_m, duration_s, route_polyline, currency, surge_multiplier,
                         fare_estimate_cents, discount_cents, points_redeemed, promo_code_id, payment_method, notes)
       VALUES ($1, $2, $3, $4, $5, $6, $7, ${pointSql(8, 9)}, $10, ${pointSql(11, 12)},
               $13, $14, $15, $16, $17, $18, $19, $20, $21, $22, $23)
       RETURNING id`,
      [
        type, initialStatus(type), user.id, quote.merchant?.id ?? null, quote.zone.id, option.vehicleClass,
        quote.pickup.address, quote.pickup.lat, quote.pickup.lng,
        dropoff.address, dropoff.lat, dropoff.lng,
        quote.route.distanceM, quote.route.durationS, quote.route.polyline, quote.currency,
        option.breakdown.surgeMultiplier, option.totalCents, discountCents, pointsRedeemed, promoId,
        paymentMethod, notes ?? null,
      ],
      db,
    );

    if (type === 'food') {
      const b = option.breakdown;
      await db.query(
        `INSERT INTO food_orders (job_id, subtotal_cents, delivery_fee_cents, service_fee_cents)
         VALUES ($1, $2, $3, $4)`,
        [job.id, b.subtotalCents, b.deliveryFeeCents, b.serviceFeeCents],
      );
      for (const item of quote.basket) {
        await db.query(
          `INSERT INTO food_order_items (job_id, menu_item_id, name_snapshot, unit_price_cents, quantity, notes)
           VALUES ($1, $2, $3, $4, $5, $6)`,
          [job.id, item.menuItemId, item.name, item.unitPriceCents, item.quantity, item.notes],
        );
      }
    }
    if (type === 'package') {
      const p = input.package;
      await db.query(
        `INSERT INTO package_details (job_id, recipient_name, recipient_phone, size, weight_kg, description, delivery_pin)
         VALUES ($1, $2, $3, $4, $5, $6, $7)`,
        [job.id, p.recipientName, p.recipientPhone, p.size, p.weightKg ?? null, p.description ?? null, deliveryPin()],
      );
    }
    if (promoId) {
      await db.query('INSERT INTO promo_redemptions (promo_id, user_id, job_id) VALUES ($1, $2, $3)', [promoId, user.id, job.id]);
      await db.query('UPDATE promo_codes SET times_used = times_used + 1 WHERE id = $1', [promoId]);
    }
    if (pointsRedeemed > 0) {
      await db.query('UPDATE reward_accounts SET points_balance = points_balance - $2 WHERE user_id = $1', [user.id, pointsRedeemed]);
      await db.query(
        `INSERT INTO reward_transactions (user_id, job_id, points, reason) VALUES ($1, $2, $3, 'redeemed')`,
        [user.id, job.id, -pointsRedeemed],
      );
    }
    await db.query(
      `INSERT INTO job_events (job_id, status, actor_id, data) VALUES ($1, 'created', $2, $3)`,
      [job.id, user.id, { routeSource: quote.route.source }],
    );
    return job.id;
  });

  const row = await getJobRow(jobId);
  publishJob(row);
  if (row.status === 'searching') {
    startDispatch(jobId).catch((err) => logger.error({ err, jobId }, 'dispatch failed'));
  }
  return row;
}

/**
 * Move a job to `to` on behalf of `actor` = { id, kind: customer|driver|merchant|admin|system, merchantId? }.
 * Every change is validated by the state machine, timestamped and logged in job_events.
 */
export async function transition(jobId, to, actor, opts = {}) {
  const { previousDriverId } = await tx(async (db) => {
    const job = await one(
      `SELECT j.*, fo.merchant_status, fo.delivery_fee_cents, pd.delivery_pin
         FROM jobs j
         LEFT JOIN food_orders fo ON fo.job_id = j.id
         LEFT JOIN package_details pd ON pd.job_id = j.id
        WHERE j.id = $1
          FOR UPDATE OF j`,
      [jobId],
      db,
    );
    if (!job) throw notFound('Job not found');
    if (actor.kind === 'customer' && job.customer_id !== actor.id) throw forbidden();
    if (actor.kind === 'driver' && job.driver_id !== actor.id) throw forbidden();
    if (actor.kind === 'merchant' && job.merchant_id !== actor.merchantId) throw forbidden();
    assertTransition(job.status, to, actor.kind);

    if (to === 'in_progress' && job.type === 'food' && job.merchant_status !== 'ready') {
      throw conflict('The restaurant has not marked this order ready yet');
    }
    if (to === 'completed' && job.type === 'package' && actor.kind === 'driver' && opts.deliveryPin !== job.delivery_pin) {
      throw unprocessable('That delivery PIN is not correct. Ask the recipient for the 4-digit PIN.');
    }

    const params = [jobId, to];
    const sets = ['status = $2'];
    if (STATUS_TIMESTAMP[to]) sets.push(`${STATUS_TIMESTAMP[to]} = now()`);
    if (to === 'searching' && job.driver_id) sets.push('driver_id = NULL', 'assigned_at = NULL');
    if (to === 'completed') sets.push('fare_final_cents = fare_estimate_cents - discount_cents');
    if (to === 'cancelled') {
      params.push(actor.id ?? null, opts.reason ?? null);
      sets.push(`cancelled_by = $${params.length - 1}`, `cancel_reason = $${params.length}`);
    }
    await db.query(`UPDATE jobs SET ${sets.join(', ')} WHERE id = $1`, params);

    if (to === 'in_progress' && job.type === 'food') {
      await db.query(`UPDATE food_orders SET merchant_status = 'picked_up' WHERE job_id = $1`, [jobId]);
    }
    if (to === 'searching' || to === 'cancelled') {
      await db.query(`UPDATE dispatch_offers SET response = 'expired', responded_at = now() WHERE job_id = $1 AND response = 'pending'`, [jobId]);
    }
    await db.query(
      'INSERT INTO job_events (job_id, status, actor_id, data) VALUES ($1, $2, $3, $4)',
      [jobId, to, actor.id ?? null, { from: job.status, by: actor.kind, ...(opts.reason ? { reason: opts.reason } : {}) }],
    );
    if (to === 'completed') await settleCompletedJob(db, job);
    if (to === 'cancelled') await unwindCancelledJob(db, job);
    return { previousDriverId: job.driver_id };
  });

  const row = await getJobRow(jobId);
  publishJob(row);
  if (to === 'searching') {
    if (previousDriverId) emitToUser(previousDriverId, 'job:released', { jobId });
    startDispatch(jobId).catch((err) => logger.error({ err, jobId }, 'redispatch failed'));
  }
  return row;
}

/** Driver earnings, pending payment record and customer reward points. */
async function settleCompletedJob(db, job) {
  const commission = await getSetting('commission');
  const rewards = await getSetting('rewards');
  const isFood = job.type === 'food';
  const payout = driverPayout({
    fareCents: isFood ? job.delivery_fee_cents : job.fare_estimate_cents,
    commissionRate: isFood ? commission.food_delivery : commission[job.type],
  });
  await db.query(
    `INSERT INTO driver_earnings (driver_id, job_id, gross_cents, commission_cents, net_cents)
     VALUES ($1, $2, $3, $4, $5)`,
    [job.driver_id, job.id, payout.grossCents, payout.commissionCents, payout.netCents],
  );
  await db.query('UPDATE drivers SET completed_jobs = completed_jobs + 1 WHERE user_id = $1', [job.driver_id]);

  const charged = job.fare_estimate_cents - job.discount_cents;
  // Payments are integrated later: record what is owed so a provider can settle it.
  await db.query(
    `INSERT INTO payments (job_id, amount_cents, currency, method, status) VALUES ($1, $2, $3, $4, 'pending')`,
    [job.id, charged, job.currency, job.payment_method],
  );

  const account = await one(
    `INSERT INTO reward_accounts (user_id) VALUES ($1)
     ON CONFLICT (user_id) DO UPDATE SET user_id = EXCLUDED.user_id
     RETURNING points_balance, lifetime_points, tier`,
    [job.customer_id],
    db,
  );
  const points = pointsForFare(charged, { minorPerPoint: rewards.minor_per_point_earned, tier: account.tier });
  if (points > 0) {
    const lifetime = account.lifetime_points + points;
    await db.query(
      `INSERT INTO reward_transactions (user_id, job_id, points, reason) VALUES ($1, $2, $3, 'job_completed')`,
      [job.customer_id, job.id, points],
    );
    await db.query(
      `UPDATE reward_accounts SET points_balance = points_balance + $2, lifetime_points = $3, tier = $4 WHERE user_id = $1`,
      [job.customer_id, points, lifetime, tierFor(lifetime)],
    );
  }
}

/** Give back points and promo usage when a job is cancelled. */
async function unwindCancelledJob(db, job) {
  if (job.points_redeemed > 0) {
    await db.query('UPDATE reward_accounts SET points_balance = points_balance + $2 WHERE user_id = $1', [job.customer_id, job.points_redeemed]);
    await db.query(
      `INSERT INTO reward_transactions (user_id, job_id, points, reason) VALUES ($1, $2, $3, 'refund_cancelled')`,
      [job.customer_id, job.id, job.points_redeemed],
    );
  }
  if (job.promo_code_id) {
    const { rowCount } = await db.query('DELETE FROM promo_redemptions WHERE job_id = $1', [job.id]);
    if (rowCount) await db.query('UPDATE promo_codes SET times_used = greatest(times_used - 1, 0) WHERE id = $1', [job.promo_code_id]);
  }
}

export { toJobDto };
