import { Router } from 'express';
import { z } from 'zod';
import { one, pointSql, query, tx } from '../db.js';
import { conflict, notFound, unprocessable } from '../lib/errors.js';
import { menuItemDto, merchantDto } from '../lib/dto.js';
import { requirePermission } from '../middleware/auth.js';
import { validate } from '../middleware/validate.js';
import { transition } from '../services/jobService.js';
import { getJobRow, listJobs, toJobDto } from '../services/jobQueries.js';
import { publishJob } from '../realtime/bus.js';
import { idParam, latitude, longitude, phone, uuid } from './schemas.js';

const router = Router();
router.use(requirePermission('merchant.operate'));

const MERCHANT_SELECT = `SELECT m.*, ST_Y(m.location::geometry) AS lat, ST_X(m.location::geometry) AS lng FROM merchants m`;

async function myMerchant(userId, { required = true } = {}) {
  const m = await one(
    `${MERCHANT_SELECT}
      WHERE m.owner_user_id = $1 OR m.id IN (SELECT merchant_id FROM merchant_members WHERE user_id = $1)
      ORDER BY m.created_at LIMIT 1`,
    [userId],
  );
  if (!m && required) throw notFound('Set up your store first');
  return m;
}

const storeSchema = z.object({
  name: z.string().trim().min(2).max(80),
  description: z.string().trim().max(500).optional(),
  cuisines: z.array(z.string().trim().min(1).max(30)).max(8).default([]),
  phone: phone.optional(),
  address: z.string().trim().min(3).max(300),
  lat: latitude,
  lng: longitude,
  prepTimeMin: z.number().int().min(1).max(180).default(20),
  logoUrl: z.string().url().max(500).optional(),
  coverUrl: z.string().url().max(500).optional(),
});

router.post('/store', validate(storeSchema), async (req, res) => {
  if (await myMerchant(req.user.id, { required: false })) throw conflict('You already have a store');
  const s = req.valid.body;
  const id = await tx(async (db) => {
    const zone = await one(`SELECT id FROM service_zones WHERE is_active AND ST_Covers(area, ${pointSql(1, 2)}) LIMIT 1`, [s.lat, s.lng], db);
    const m = await one(
      `INSERT INTO merchants (owner_user_id, zone_id, name, description, cuisines, phone, address, location, prep_time_min, logo_url, cover_url)
       VALUES ($1, $2, $3, $4, $5, $6, $7, ${pointSql(8, 9)}, $10, $11, $12) RETURNING id`,
      [req.user.id, zone?.id ?? null, s.name, s.description ?? null, s.cuisines, s.phone ?? null, s.address, s.lat, s.lng,
        s.prepTimeMin, s.logoUrl ?? null, s.coverUrl ?? null],
      db,
    );
    await db.query(`INSERT INTO merchant_members (merchant_id, user_id, member_role) VALUES ($1, $2, 'owner')`, [m.id, req.user.id]);
    return m.id;
  });
  res.status(201).json(merchantDto(await one(`${MERCHANT_SELECT} WHERE m.id = $1`, [id])));
});

router.get('/store', async (req, res) => res.json(merchantDto(await myMerchant(req.user.id))));

const storePatch = storeSchema.partial().extend({ isOpen: z.boolean().optional() })
  .refine((s) => (s.lat == null) === (s.lng == null), { message: 'Send lat and lng together', path: ['lat'] });

router.patch('/store', validate(storePatch), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const s = req.valid.body;
  if (s.isOpen && m.status !== 'approved') throw unprocessable('Your store can open once SwiftRide approves it');
  await query(
    `UPDATE merchants SET
        name = coalesce($2, name), description = coalesce($3, description), cuisines = coalesce($4, cuisines),
        phone = coalesce($5, phone), address = coalesce($6, address),
        location = CASE WHEN $7::float8 IS NULL THEN location ELSE ${pointSql(7, 8)} END,
        prep_time_min = coalesce($9, prep_time_min), is_open = coalesce($10, is_open),
        logo_url = coalesce($11, logo_url), cover_url = coalesce($12, cover_url)
      WHERE id = $1`,
    [m.id, s.name ?? null, s.description ?? null, s.cuisines ?? null, s.phone ?? null, s.address ?? null,
      s.lat ?? null, s.lng ?? null, s.prepTimeMin ?? null, s.isOpen ?? null, s.logoUrl ?? null, s.coverUrl ?? null],
  );
  res.json(merchantDto(await myMerchant(req.user.id)));
});

// ----- Menu ---------------------------------------------------------------
router.get('/menu', async (req, res) => {
  const m = await myMerchant(req.user.id);
  const [{ rows: categories }, { rows: items }] = await Promise.all([
    query('SELECT id, name, sort_order FROM menu_categories WHERE merchant_id = $1 ORDER BY sort_order, name', [m.id]),
    query('SELECT * FROM menu_items WHERE merchant_id = $1 ORDER BY sort_order, name', [m.id]),
  ]);
  res.json({
    categories: categories.map((c) => ({ id: c.id, name: c.name, sortOrder: c.sort_order })),
    items: items.map(menuItemDto),
  });
});

const categorySchema = z.object({ name: z.string().trim().min(1).max(60), sortOrder: z.number().int().min(0).max(999).default(0) });

router.post('/menu/categories', validate(categorySchema), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const c = await one(
    'INSERT INTO menu_categories (merchant_id, name, sort_order) VALUES ($1, $2, $3) RETURNING id, name, sort_order',
    [m.id, req.valid.body.name, req.valid.body.sortOrder],
  );
  res.status(201).json({ id: c.id, name: c.name, sortOrder: c.sort_order });
});

router.patch('/menu/categories/:id', validate(idParam, 'params'), validate(categorySchema.partial()), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const c = await one(
    `UPDATE menu_categories SET name = coalesce($3, name), sort_order = coalesce($4, sort_order)
      WHERE id = $1 AND merchant_id = $2 RETURNING id, name, sort_order`,
    [req.valid.params.id, m.id, req.valid.body.name ?? null, req.valid.body.sortOrder ?? null],
  );
  if (!c) throw notFound('Category not found');
  res.json({ id: c.id, name: c.name, sortOrder: c.sort_order });
});

router.delete('/menu/categories/:id', validate(idParam, 'params'), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const { rowCount } = await query('DELETE FROM menu_categories WHERE id = $1 AND merchant_id = $2', [req.valid.params.id, m.id]);
  if (!rowCount) throw notFound('Category not found');
  res.status(204).end();
});

const itemSchema = z.object({
  categoryId: uuid.nullable().optional(),
  name: z.string().trim().min(1).max(80),
  description: z.string().trim().max(300).optional(),
  priceCents: z.number().int().min(0).max(100_000),
  imageUrl: z.string().url().max(500).optional(),
  isAvailable: z.boolean().default(true),
  sortOrder: z.number().int().min(0).max(999).default(0),
});

async function assertOwnCategory(merchantId, categoryId) {
  if (!categoryId) return;
  const ok = await one('SELECT 1 FROM menu_categories WHERE id = $1 AND merchant_id = $2', [categoryId, merchantId]);
  if (!ok) throw unprocessable('That category does not belong to your store');
}

router.post('/menu/items', validate(itemSchema), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const i = req.valid.body;
  await assertOwnCategory(m.id, i.categoryId);
  const item = await one(
    `INSERT INTO menu_items (merchant_id, category_id, name, description, price_cents, image_url, is_available, sort_order)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
    [m.id, i.categoryId ?? null, i.name, i.description ?? null, i.priceCents, i.imageUrl ?? null, i.isAvailable, i.sortOrder],
  );
  res.status(201).json(menuItemDto(item));
});

const itemPatch = z.object({
  categoryId: uuid.nullable().optional(),
  name: z.string().trim().min(1).max(80).optional(),
  description: z.string().trim().max(300).optional(),
  priceCents: z.number().int().min(0).max(100_000).optional(),
  imageUrl: z.string().url().max(500).optional(),
  isAvailable: z.boolean().optional(),
  sortOrder: z.number().int().min(0).max(999).optional(),
});

router.patch('/menu/items/:id', validate(idParam, 'params'), validate(itemPatch), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const i = req.valid.body;
  await assertOwnCategory(m.id, i.categoryId);
  const item = await one(
    `UPDATE menu_items SET
        category_id = CASE WHEN $3::boolean THEN $4::uuid ELSE category_id END,
        name = coalesce($5, name), description = coalesce($6, description), price_cents = coalesce($7, price_cents),
        image_url = coalesce($8, image_url), is_available = coalesce($9, is_available), sort_order = coalesce($10, sort_order)
      WHERE id = $1 AND merchant_id = $2 RETURNING *`,
    [req.valid.params.id, m.id, i.categoryId !== undefined, i.categoryId ?? null, i.name ?? null, i.description ?? null,
      i.priceCents ?? null, i.imageUrl ?? null, i.isAvailable ?? null, i.sortOrder ?? null],
  );
  if (!item) throw notFound('Item not found');
  res.json(menuItemDto(item));
});

router.delete('/menu/items/:id', validate(idParam, 'params'), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const { rowCount } = await query('DELETE FROM menu_items WHERE id = $1 AND merchant_id = $2', [req.valid.params.id, m.id]);
  if (!rowCount) throw notFound('Item not found');
  res.status(204).end();
});

// ----- Orders -------------------------------------------------------------
const ordersQuery = z.object({ scope: z.enum(['active', 'past']).default('active'), limit: z.coerce.number().int().min(1).max(100).default(50) });

router.get('/orders', validate(ordersQuery, 'query'), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const { scope, limit } = req.valid.query;
  const filter = scope === 'active' ? `j.status NOT IN ('completed', 'cancelled')` : `j.status IN ('completed', 'cancelled')`;
  const rows = await listJobs(`j.merchant_id = $1 AND ${filter}`, [m.id], { limit });
  res.json({ items: rows.map((r) => toJobDto(r, 'merchant')) });
});

/** Move the kitchen status forward; only from the listed states. */
async function setKitchenStatus(merchantId, jobId, to, from, extra = '') {
  const row = await one(
    `UPDATE food_orders fo SET merchant_status = $3 ${extra}
       FROM jobs j
      WHERE fo.job_id = $1 AND j.id = fo.job_id AND j.merchant_id = $2
        AND fo.merchant_status = ANY($4::merchant_order_status[]) AND j.status <> 'cancelled'
      RETURNING fo.job_id`,
    [jobId, merchantId, to, from],
  );
  if (!row) throw conflict('This order cannot be updated from its current state');
}

const acceptSchema = z.object({ prepEtaMin: z.number().int().min(1).max(180).optional() });

router.post('/orders/:id/accept', validate(idParam, 'params'), validate(acceptSchema), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const jobId = req.valid.params.id;
  const eta = req.valid.body.prepEtaMin ?? m.prep_time_min;
  await setKitchenStatus(m.id, jobId, 'accepted', ['placed'], `, accepted_at = now(), prep_eta_min = ${Number(eta)}`);
  try {
    // Accepting releases the order to driver dispatch.
    const row = await transition(jobId, 'searching', { id: req.user.id, kind: 'merchant', merchantId: m.id });
    res.json(toJobDto(row, 'merchant'));
  } catch (err) {
    await query(`UPDATE food_orders SET merchant_status = 'placed', accepted_at = NULL WHERE job_id = $1`, [jobId]);
    throw err;
  }
});

const rejectSchema = z.object({ reason: z.string().trim().min(2).max(300) });

router.post('/orders/:id/reject', validate(idParam, 'params'), validate(rejectSchema), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const jobId = req.valid.params.id;
  await setKitchenStatus(m.id, jobId, 'rejected', ['placed']);
  await query('UPDATE food_orders SET rejected_reason = $2 WHERE job_id = $1', [jobId, req.valid.body.reason]);
  const row = await transition(jobId, 'cancelled', { id: req.user.id, kind: 'merchant', merchantId: m.id }, {
    reason: `${m.name} could not take this order: ${req.valid.body.reason}`,
  });
  res.json(toJobDto(row, 'merchant'));
});

router.post('/orders/:id/preparing', validate(idParam, 'params'), async (req, res) => {
  const m = await myMerchant(req.user.id);
  await setKitchenStatus(m.id, req.valid.params.id, 'preparing', ['accepted']);
  const row = await getJobRow(req.valid.params.id);
  publishJob(row);
  res.json(toJobDto(row, 'merchant'));
});

router.post('/orders/:id/ready', validate(idParam, 'params'), async (req, res) => {
  const m = await myMerchant(req.user.id);
  await setKitchenStatus(m.id, req.valid.params.id, 'ready', ['accepted', 'preparing'], ', ready_at = now()');
  const row = await getJobRow(req.valid.params.id);
  publishJob(row);
  res.json(toJobDto(row, 'merchant'));
});

// ----- Insights -----------------------------------------------------------
const insightsQuery = z.object({ days: z.coerce.number().int().min(1).max(365).default(30) });

router.get('/insights', validate(insightsQuery, 'query'), async (req, res) => {
  const m = await myMerchant(req.user.id);
  const { days } = req.valid.query;
  const params = [m.id, days];
  const since = `j.requested_at >= current_date - ($2::int - 1)`;
  const [summary, { rows: daily }, { rows: topItems }] = await Promise.all([
    one(
      `SELECT count(*) AS orders,
              count(*) FILTER (WHERE j.status = 'completed') AS completed,
              count(*) FILTER (WHERE j.status = 'cancelled') AS cancelled,
              coalesce(sum(fo.subtotal_cents) FILTER (WHERE j.status = 'completed'), 0) AS sales_cents,
              round(avg(EXTRACT(EPOCH FROM (fo.ready_at - fo.accepted_at)) / 60) FILTER (WHERE fo.ready_at IS NOT NULL)) AS avg_prep_min
         FROM jobs j JOIN food_orders fo ON fo.job_id = j.id
        WHERE j.merchant_id = $1 AND ${since}`,
      params,
    ),
    query(
      `SELECT date_trunc('day', j.requested_at)::date AS day, count(*) AS orders,
              coalesce(sum(fo.subtotal_cents) FILTER (WHERE j.status = 'completed'), 0) AS sales_cents
         FROM jobs j JOIN food_orders fo ON fo.job_id = j.id
        WHERE j.merchant_id = $1 AND ${since}
        GROUP BY 1 ORDER BY 1`,
      params,
    ),
    query(
      `SELECT i.name_snapshot AS name, sum(i.quantity) AS quantity, sum(i.quantity * i.unit_price_cents) AS sales_cents
         FROM food_order_items i JOIN jobs j ON j.id = i.job_id
        WHERE j.merchant_id = $1 AND j.status = 'completed' AND ${since}
        GROUP BY 1 ORDER BY 2 DESC LIMIT 5`,
      params,
    ),
  ]);
  const commission = Number(m.commission_rate);
  res.json({
    days,
    orders: summary.orders,
    completed: summary.completed,
    cancelled: summary.cancelled,
    salesCents: summary.sales_cents,
    payoutCents: Math.round(summary.sales_cents * (1 - commission)),
    commissionRate: commission,
    avgPrepMin: summary.avg_prep_min,
    rating: m.rating_avg,
    ratingCount: m.rating_count,
    daily: daily.map((d) => ({ day: d.day, orders: d.orders, salesCents: d.sales_cents })),
    topItems: topItems.map((t) => ({ name: t.name, quantity: t.quantity, salesCents: t.sales_cents })),
  });
});

export default router;
