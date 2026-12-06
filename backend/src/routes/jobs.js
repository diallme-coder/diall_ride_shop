import { Router } from 'express';
import { z } from 'zod';
import { one, query } from '../db.js';
import { conflict, forbidden, notFound, unprocessable } from '../lib/errors.js';
import { estimateRoute } from '../domain/geo.js';
import { evaluatePromo } from '../domain/promo.js';
import { nextTier } from '../domain/rewards.js';
import { requirePermission, userCan } from '../middleware/auth.js';
import { validate } from '../middleware/validate.js';
import { buildQuotes } from '../services/pricingService.js';
import { createJob, transition } from '../services/jobService.js';
import { getJobRow, listJobs, toJobDto, viewerFor } from '../services/jobQueries.js';
import { idParam, jobRequest, jobType, paging, quoteRequest } from './schemas.js';

const router = Router();

/** Load a job the current user may see, with their viewer role. */
async function loadVisibleJob(req) {
  const row = await getJobRow(req.valid.params.id);
  if (!row) throw notFound('Job not found');
  const viewer = await viewerFor(row, req.user, userCan(req, 'jobs.read_all'));
  if (!viewer) throw notFound('Job not found');
  return { row, viewer };
}

router.post('/quotes', requirePermission('jobs.create'), validate(quoteRequest), async (req, res) => {
  const body = req.valid.body;
  const q = await buildQuotes({ ...body, merchantId: body.food?.merchantId, items: body.food?.items });
  res.json({
    zone: { id: q.zone.id, name: q.zone.name },
    currency: q.currency,
    route: q.route,
    pickup: q.pickup,
    dropoff: q.dropoff,
    merchant: q.merchant,
    basket: q.basket,
    options: q.options,
  });
});

router.post('/jobs', requirePermission('jobs.create'), validate(jobRequest), async (req, res) => {
  const body = req.valid.body;
  if (body.type === 'ride') {
    const active = await one(
      `SELECT code FROM jobs WHERE customer_id = $1 AND type = 'ride' AND status NOT IN ('completed', 'cancelled')`,
      [req.user.id],
    );
    if (active) throw conflict(`You already have a ride in progress (${active.code})`);
  }
  const row = await createJob(req.user, body);
  res.status(201).json(toJobDto(row, 'customer'));
});

const listSchema = paging.extend({ scope: z.enum(['active', 'past', 'all']).default('all'), type: jobType.optional() });

router.get('/jobs', validate(listSchema, 'query'), async (req, res) => {
  const { scope, type, limit, offset } = req.valid.query;
  const where = ['j.customer_id = $1'];
  const params = [req.user.id];
  if (scope === 'active') where.push(`j.status NOT IN ('completed', 'cancelled')`);
  if (scope === 'past') where.push(`j.status IN ('completed', 'cancelled')`);
  if (type) {
    params.push(type);
    where.push(`j.type = $${params.length}`);
  }
  const rows = await listJobs(where.join(' AND '), params, { limit, offset });
  res.json({ items: rows.map((r) => toJobDto(r, 'customer')) });
});

router.get('/jobs/:id', validate(idParam, 'params'), async (req, res) => {
  const { row, viewer } = await loadVisibleJob(req);
  res.json(toJobDto(row, viewer));
});

router.get('/jobs/:id/events', validate(idParam, 'params'), async (req, res) => {
  const { row } = await loadVisibleJob(req);
  const { rows } = await query(
    `SELECT status, data, created_at FROM job_events WHERE job_id = $1 AND status <> 'dispatch_round' ORDER BY created_at`,
    [row.id],
  );
  res.json({ items: rows });
});

/** Snapshot for polling clients: driver position and ETA to the next stop. */
router.get('/jobs/:id/track', validate(idParam, 'params'), async (req, res) => {
  const { row } = await loadVisibleJob(req);
  const driver = row.driver_lat != null ? { lat: row.driver_lat, lng: row.driver_lng, heading: row.driver_heading, at: row.driver_seen_at } : null;
  const target = row.status === 'in_progress'
    ? { lat: row.dropoff_lat, lng: row.dropoff_lng }
    : { lat: row.pickup_lat, lng: row.pickup_lng };
  res.json({
    status: row.status,
    driver,
    etaSeconds: driver ? estimateRoute(driver, target).durationS : null,
    heading: row.status === 'in_progress' ? 'dropoff' : 'pickup',
  });
});

const cancelSchema = z.object({ reason: z.string().trim().max(300).optional() });

router.post('/jobs/:id/cancel', validate(idParam, 'params'), validate(cancelSchema), async (req, res) => {
  const { row, viewer } = await loadVisibleJob(req);
  if (viewer !== 'customer') throw forbidden('Only the customer can cancel here');
  const updated = await transition(row.id, 'cancelled', { id: req.user.id, kind: 'customer' }, { reason: req.valid.body.reason ?? 'Cancelled by customer' });
  res.json(toJobDto(updated, 'customer'));
});

const ratingSchema = z.object({
  target: z.enum(['driver', 'customer', 'merchant']),
  stars: z.number().int().min(1).max(5),
  comment: z.string().trim().max(500).optional(),
  tags: z.array(z.string().trim().min(1).max(30)).max(8).default([]),
});

const RATEABLE = { customer: ['driver', 'merchant'], driver: ['customer'], merchant: ['driver'] };

router.post('/jobs/:id/ratings', requirePermission('ratings.create'), validate(idParam, 'params'), validate(ratingSchema), async (req, res) => {
  const { row, viewer } = await loadVisibleJob(req);
  const { target, stars, comment, tags } = req.valid.body;
  if (row.status !== 'completed') throw unprocessable('You can rate once the job is completed');
  if (!RATEABLE[viewer]?.includes(target)) throw forbidden(`You cannot rate the ${target} on this job`);
  const targetId = { driver: row.driver_id, customer: row.customer_id, merchant: row.merchant_id }[target];
  if (!targetId) throw unprocessable(`This job has no ${target} to rate`);
  try {
    const rating = await one(
      `INSERT INTO ratings (job_id, rater_id, target, target_id, stars, comment, tags)
       VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id, created_at`,
      [row.id, req.user.id, target, targetId, stars, comment ?? null, tags],
    );
    res.status(201).json({ id: rating.id, target, stars, comment, tags, createdAt: rating.created_at });
  } catch (err) {
    if (err.code === '23505') throw conflict('You already rated this');
    throw err;
  }
});

router.get('/rewards', requirePermission('rewards.use'), async (req, res) => {
  const account = await one(
    `INSERT INTO reward_accounts (user_id) VALUES ($1)
     ON CONFLICT (user_id) DO UPDATE SET user_id = EXCLUDED.user_id
     RETURNING points_balance, lifetime_points, tier`,
    [req.user.id],
  );
  const { rows } = await query(
    `SELECT t.points, t.reason, t.created_at, j.code AS job_code
       FROM reward_transactions t LEFT JOIN jobs j ON j.id = t.job_id
      WHERE t.user_id = $1 ORDER BY t.created_at DESC LIMIT 30`,
    [req.user.id],
  );
  res.json({
    points: account.points_balance,
    lifetimePoints: account.lifetime_points,
    tier: account.tier,
    nextTier: nextTier(account.lifetime_points),
    history: rows,
  });
});

const promoCheck = z.object({ code: z.string().trim().min(1).max(40), type: jobType, subtotalCents: z.number().int().min(0) });

router.post('/promos/validate', requirePermission('jobs.create'), validate(promoCheck), async (req, res) => {
  const { code, type, subtotalCents } = req.valid.body;
  const promo = await one('SELECT * FROM promo_codes WHERE upper(code) = upper($1)', [code]);
  const uses = promo
    ? (await one('SELECT count(*) AS n FROM promo_redemptions WHERE promo_id = $1 AND user_id = $2', [promo.id, req.user.id])).n
    : 0;
  const result = promo ? evaluatePromo(promo, { subtotalCents, jobType: type, userUses: uses }) : { ok: false, reason: 'Code not found' };
  res.json({ code: code.toUpperCase(), ...result, description: result.ok ? promo.description : undefined });
});

export default router;
