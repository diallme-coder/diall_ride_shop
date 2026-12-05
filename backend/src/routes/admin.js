import { Router } from 'express';
import { z } from 'zod';
import { latLngSql, one, query, tx } from '../db.js';
import { badRequest, forbidden, notFound, unprocessable } from '../lib/errors.js';
import { audit } from '../lib/audit.js';
import { merchantDto, userDto } from '../lib/dto.js';
import { missingDocuments } from '../domain/dispatch.js';
import { requirePermission } from '../middleware/auth.js';
import { validate } from '../middleware/validate.js';
import { transition } from '../services/jobService.js';
import { getJobRow, listJobs, toJobDto } from '../services/jobQueries.js';
import { emitToUser } from '../realtime/bus.js';
import { idParam, jobType, paging, uuid, vehicleClass } from './schemas.js';

const router = Router();
const notify = (db, userId, title, body, data = {}) =>
  db.query('INSERT INTO notifications (user_id, title, body, data) VALUES ($1, $2, $3, $4)', [userId, title, body, data]);

// ----- Dashboard ------------------------------------------------------------
router.get('/overview', requirePermission('analytics.read'), async (_req, res) => {
  const row = await one(`
    SELECT
      (SELECT count(*) FROM jobs WHERE requested_at >= date_trunc('day', now())) AS jobs_today,
      (SELECT count(*) FROM jobs WHERE status = 'completed' AND completed_at >= date_trunc('day', now())) AS completed_today,
      (SELECT coalesce(sum(fare_final_cents), 0) FROM jobs WHERE status = 'completed' AND completed_at >= date_trunc('day', now())) AS gmv_today_cents,
      (SELECT coalesce(sum(fare_final_cents), 0) FROM jobs WHERE status = 'completed' AND completed_at >= now() - interval '30 days') AS gmv_30d_cents,
      (SELECT count(*) FROM jobs WHERE status NOT IN ('completed', 'cancelled')) AS active_jobs,
      (SELECT count(*) FROM drivers WHERE is_online) AS online_drivers,
      (SELECT count(*) FROM drivers WHERE verification_status = 'pending') AS pending_drivers,
      (SELECT count(*) FROM driver_documents WHERE status = 'pending') AS pending_documents,
      (SELECT count(*) FROM merchants WHERE status = 'pending') AS pending_merchants,
      (SELECT count(*) FROM users WHERE role_key = 'customer') AS customers,
      (SELECT count(*) FROM users WHERE role_key = 'driver') AS drivers,
      (SELECT count(*) FROM merchants WHERE status = 'approved') AS merchants,
      (SELECT count(*) FROM users WHERE created_at >= now() - interval '7 days') AS new_users_7d,
      (SELECT round(avg(stars)::numeric, 2) FROM ratings WHERE created_at >= now() - interval '30 days') AS avg_rating_30d`);
  res.json(Object.fromEntries(Object.entries(row).map(([k, v]) => [k.replace(/_([a-z0-9])/g, (_, c) => c.toUpperCase()), v])));
});

const analyticsQuery = z.object({ days: z.coerce.number().int().min(1).max(365).default(30) });

router.get('/analytics', requirePermission('analytics.read'), validate(analyticsQuery, 'query'), async (req, res) => {
  const { days } = req.valid.query;
  const [{ rows: daily }, { rows: byType }, { rows: topMerchants }, { rows: cancelReasons }, { rows: hourly }] = await Promise.all([
    query(
      `SELECT day, sum(jobs) AS jobs, sum(completed) AS completed, sum(cancelled) AS cancelled, sum(gmv_cents) AS gmv_cents
         FROM v_daily_job_stats WHERE day >= current_date - ($1::int - 1) GROUP BY day ORDER BY day`,
      [days],
    ),
    query(
      `SELECT type, sum(jobs) AS jobs, sum(completed) AS completed, sum(gmv_cents) AS gmv_cents,
              round(avg(avg_assign_seconds)) AS avg_assign_seconds
         FROM v_daily_job_stats WHERE day >= current_date - ($1::int - 1) GROUP BY type ORDER BY type`,
      [days],
    ),
    query(
      `SELECT m.id, m.name, count(*) AS orders, coalesce(sum(fo.subtotal_cents), 0) AS sales_cents, m.rating_avg
         FROM jobs j JOIN merchants m ON m.id = j.merchant_id JOIN food_orders fo ON fo.job_id = j.id
        WHERE j.status = 'completed' AND j.requested_at >= current_date - ($1::int - 1)
        GROUP BY m.id ORDER BY sales_cents DESC LIMIT 5`,
      [days],
    ),
    query(
      `SELECT coalesce(cancel_reason, 'No reason given') AS reason, count(*) AS count
         FROM jobs WHERE status = 'cancelled' AND requested_at >= current_date - ($1::int - 1)
        GROUP BY 1 ORDER BY 2 DESC LIMIT 5`,
      [days],
    ),
    query(
      `SELECT EXTRACT(HOUR FROM requested_at)::int AS hour, count(*) AS jobs
         FROM jobs WHERE requested_at >= current_date - ($1::int - 1) GROUP BY 1 ORDER BY 1`,
      [days],
    ),
  ]);
  res.json({
    days,
    daily: daily.map((d) => ({ day: d.day, jobs: d.jobs, completed: d.completed, cancelled: d.cancelled, gmvCents: d.gmv_cents })),
    byType: byType.map((t) => ({ type: t.type, jobs: t.jobs, completed: t.completed, gmvCents: t.gmv_cents, avgAssignSeconds: t.avg_assign_seconds })),
    topMerchants: topMerchants.map((m) => ({ id: m.id, name: m.name, orders: m.orders, salesCents: m.sales_cents, rating: m.rating_avg })),
    cancelReasons,
    hourly,
  });
});

/** Everything the live operations map needs in one call; updates then stream over the 'ops' socket room. */
router.get('/live', requirePermission('jobs.read_all'), async (_req, res) => {
  const [{ rows: drivers }, jobs] = await Promise.all([
    query(
      `SELECT d.user_id AS id, u.full_name AS name, ${latLngSql('d.current_location', 'p')}, d.heading, d.last_seen_at,
              v.vehicle_class, EXISTS (SELECT 1 FROM jobs a WHERE a.driver_id = d.user_id
                                         AND a.status IN ('assigned', 'arriving', 'arrived', 'in_progress')) AS busy
         FROM drivers d JOIN users u ON u.id = d.user_id
         LEFT JOIN vehicles v ON v.driver_id = d.user_id AND v.is_active
        WHERE d.is_online AND d.current_location IS NOT NULL`,
    ),
    listJobs(`j.status NOT IN ('completed', 'cancelled')`, [], { limit: 200 }),
  ]);
  res.json({
    drivers: drivers.map((d) => ({
      id: d.id, name: d.name, lat: d.p_lat, lng: d.p_lng, heading: d.heading,
      lastSeenAt: d.last_seen_at, vehicleClass: d.vehicle_class, busy: d.busy,
    })),
    jobs: jobs.map((r) => toJobDto(r, 'staff')),
  });
});

// ----- Users ----------------------------------------------------------------
const usersQuery = paging.extend({
  role: z.string().max(40).optional(),
  status: z.enum(['active', 'suspended', 'deleted']).optional(),
  q: z.string().trim().max(80).optional(),
});

router.get('/users', requirePermission('users.read'), validate(usersQuery, 'query'), async (req, res) => {
  const { role, status, q, limit, offset } = req.valid.query;
  const { rows } = await query(
    `SELECT u.*, count(*) OVER () AS total FROM users u
      WHERE ($1::text IS NULL OR u.role_key = $1) AND ($2::account_status IS NULL OR u.status = $2)
        AND ($3::text IS NULL OR u.full_name ILIKE '%' || $3 || '%' OR u.email ILIKE '%' || $3 || '%' OR u.phone LIKE '%' || $3 || '%')
      ORDER BY u.created_at DESC LIMIT $4 OFFSET $5`,
    [role ?? null, status ?? null, q || null, limit, offset],
  );
  res.json({ total: rows[0]?.total ?? 0, items: rows.map((u) => ({ ...userDto(u), lastLoginAt: u.last_login_at })) });
});

const userStatusSchema = z.object({ status: z.enum(['active', 'suspended']), reason: z.string().trim().max(300).optional() });

router.patch('/users/:id/status', requirePermission('users.manage'), validate(idParam, 'params'), validate(userStatusSchema), async (req, res) => {
  const { id } = req.valid.params;
  const { status, reason } = req.valid.body;
  if (id === req.user.id) throw badRequest('You cannot change your own status');
  const updated = await tx(async (db) => {
    const before = await one('SELECT * FROM users WHERE id = $1 FOR UPDATE', [id], db);
    if (!before) throw notFound('User not found');
    if (before.role_key === 'super_admin' && req.user.role !== 'super_admin') throw forbidden('Only a Super Admin can change another Super Admin');
    const after = await one('UPDATE users SET status = $2 WHERE id = $1 RETURNING *', [id, status], db);
    if (status === 'suspended') {
      await db.query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [id]);
      await db.query('UPDATE drivers SET is_online = false WHERE user_id = $1', [id]);
    }
    await audit(db, { actorId: req.user.id, action: `user.${status}`, entity: 'user', entityId: id, before: { status: before.status }, after: { status, reason }, ip: req.ip });
    return after;
  });
  res.json(userDto(updated));
});

// ----- Driver verification -------------------------------------------------
const driversQuery = paging.extend({ status: z.enum(['pending', 'approved', 'rejected', 'suspended']).optional() });

router.get('/drivers', requirePermission('drivers.read'), validate(driversQuery, 'query'), async (req, res) => {
  const { status, limit, offset } = req.valid.query;
  const { rows } = await query(
    `SELECT d.*, u.full_name, u.email, u.phone, u.avatar_url, u.created_at AS joined_at,
            v.vehicle_class, v.make, v.model, v.plate_number,
            (SELECT count(*) FROM driver_documents dd WHERE dd.driver_id = d.user_id AND dd.status = 'pending') AS pending_docs,
            count(*) OVER () AS total
       FROM drivers d JOIN users u ON u.id = d.user_id
       LEFT JOIN vehicles v ON v.driver_id = d.user_id AND v.is_active
      WHERE ($1::verification_status IS NULL OR d.verification_status = $1)
      ORDER BY d.updated_at DESC LIMIT $2 OFFSET $3`,
    [status ?? null, limit, offset],
  );
  res.json({
    total: rows[0]?.total ?? 0,
    items: rows.map((d) => ({
      id: d.user_id, fullName: d.full_name, email: d.email, phone: d.phone, avatarUrl: d.avatar_url, joinedAt: d.joined_at,
      verificationStatus: d.verification_status, isOnline: d.is_online, rating: d.rating_avg, completedJobs: d.completed_jobs,
      pendingDocuments: d.pending_docs,
      vehicle: d.plate_number ? { vehicleClass: d.vehicle_class, make: d.make, model: d.model, plateNumber: d.plate_number } : null,
    })),
  });
});

router.get('/drivers/:id', requirePermission('drivers.read'), validate(idParam, 'params'), async (req, res) => {
  const { id } = req.valid.params;
  const d = await one(
    `SELECT d.*, u.full_name, u.email, u.phone, u.avatar_url, u.created_at AS joined_at, r.full_name AS reviewed_by_name
       FROM drivers d JOIN users u ON u.id = d.user_id LEFT JOIN users r ON r.id = d.reviewed_by
      WHERE d.user_id = $1`,
    [id],
  );
  if (!d) throw notFound('Driver not found');
  const [vehicle, { rows: documents }] = await Promise.all([
    one('SELECT * FROM vehicles WHERE driver_id = $1 AND is_active', [id]),
    query('SELECT * FROM driver_documents WHERE driver_id = $1 ORDER BY uploaded_at DESC', [id]),
  ]);
  const latest = [...new Map(documents.map((doc) => [doc.doc_type, doc])).values()];
  res.json({
    id: d.user_id, fullName: d.full_name, email: d.email, phone: d.phone, avatarUrl: d.avatar_url, joinedAt: d.joined_at,
    verificationStatus: d.verification_status, rejectionReason: d.rejection_reason,
    reviewedBy: d.reviewed_by_name, reviewedAt: d.reviewed_at,
    rating: d.rating_avg, ratingCount: d.rating_count, completedJobs: d.completed_jobs, isOnline: d.is_online,
    vehicle: vehicle && { vehicleClass: vehicle.vehicle_class, make: vehicle.make, model: vehicle.model, year: vehicle.year, color: vehicle.color, plateNumber: vehicle.plate_number },
    documents: documents.map((doc) => ({
      id: doc.id, docType: doc.doc_type, fileUrl: doc.file_url, expiresAt: doc.expires_at,
      status: doc.status, notes: doc.notes, uploadedAt: doc.uploaded_at, reviewedAt: doc.reviewed_at,
    })),
    missingDocuments: missingDocuments(latest),
  });
});

const documentDecision = z.object({ status: z.enum(['approved', 'rejected']), notes: z.string().trim().max(300).optional() });

router.patch('/documents/:id', requirePermission('drivers.verify'), validate(idParam, 'params'), validate(documentDecision), async (req, res) => {
  const { status, notes } = req.valid.body;
  if (status === 'rejected' && !notes) throw badRequest('Tell the driver why the document was rejected');
  const doc = await tx(async (db) => {
    const d = await one(
      `UPDATE driver_documents SET status = $2, notes = $3, reviewed_by = $4, reviewed_at = now()
        WHERE id = $1 RETURNING *`,
      [req.valid.params.id, status, notes ?? null, req.user.id],
      db,
    );
    if (!d) throw notFound('Document not found');
    await audit(db, { actorId: req.user.id, action: `document.${status}`, entity: 'driver_document', entityId: d.id, after: { docType: d.doc_type, notes }, ip: req.ip });
    if (status === 'rejected') {
      await notify(db, d.driver_id, 'Document needs attention', `Your ${d.doc_type.replaceAll('_', ' ')} was not accepted: ${notes}`, { docId: d.id });
    }
    return d;
  });
  res.json({ id: doc.id, docType: doc.doc_type, status: doc.status, notes: doc.notes, reviewedAt: doc.reviewed_at });
});

const driverDecision = z.object({ decision: z.enum(['approve', 'reject', 'suspend', 'reinstate']), reason: z.string().trim().max(300).optional() });

router.post('/drivers/:id/decision', requirePermission('drivers.verify'), validate(idParam, 'params'), validate(driverDecision), async (req, res) => {
  const { id } = req.valid.params;
  const { decision, reason } = req.valid.body;
  if ((decision === 'reject' || decision === 'suspend') && !reason) throw badRequest('A reason is required');
  const result = await tx(async (db) => {
    const before = await one('SELECT * FROM drivers WHERE user_id = $1 FOR UPDATE', [id], db);
    if (!before) throw notFound('Driver not found');
    if (decision === 'approve' || decision === 'reinstate') {
      const { rows: docs } = await db.query(
        'SELECT DISTINCT ON (doc_type) doc_type, status FROM driver_documents WHERE driver_id = $1 ORDER BY doc_type, uploaded_at DESC',
        [id],
      );
      const missing = missingDocuments(docs);
      if (missing.length) throw unprocessable('Approve these documents first', { missingDocuments: missing });
      const vehicle = await one('SELECT 1 FROM vehicles WHERE driver_id = $1 AND is_active', [id], db);
      if (!vehicle) throw unprocessable('The driver has not added a vehicle');
    }
    const status = { approve: 'approved', reinstate: 'approved', reject: 'rejected', suspend: 'suspended' }[decision];
    const after = await one(
      `UPDATE drivers SET verification_status = $2, rejection_reason = $3, reviewed_by = $4, reviewed_at = now(),
              is_online = CASE WHEN $2 = 'approved' THEN is_online ELSE false END
        WHERE user_id = $1 RETURNING *`,
      [id, status, status === 'approved' ? null : reason, req.user.id],
      db,
    );
    await audit(db, {
      actorId: req.user.id, action: `driver.${decision}`, entity: 'driver', entityId: id,
      before: { status: before.verification_status }, after: { status, reason }, ip: req.ip,
    });
    const message = {
      approve: ['You are approved!', 'Welcome to SwiftRide. You can go online now.'],
      reinstate: ['Account reinstated', 'You can go online again.'],
      reject: ['Application not approved', reason],
      suspend: ['Account suspended', reason],
    }[decision];
    await notify(db, id, message[0], message[1], { decision });
    return after;
  });
  emitToUser(id, 'account:updated', { verificationStatus: result.verification_status });
  res.json({ id, verificationStatus: result.verification_status, rejectionReason: result.rejection_reason });
});

// ----- Merchants ------------------------------------------------------------
const merchantsQuery = paging.extend({ status: z.enum(['pending', 'approved', 'rejected', 'suspended']).optional(), q: z.string().trim().max(80).optional() });

router.get('/merchants', requirePermission('merchants.read'), validate(merchantsQuery, 'query'), async (req, res) => {
  const { status, q, limit, offset } = req.valid.query;
  const { rows } = await query(
    `SELECT m.*, ST_Y(m.location::geometry) AS lat, ST_X(m.location::geometry) AS lng,
            u.full_name AS owner_name, u.email AS owner_email, count(*) OVER () AS total
       FROM merchants m JOIN users u ON u.id = m.owner_user_id
      WHERE ($1::verification_status IS NULL OR m.status = $1) AND ($2::text IS NULL OR m.name ILIKE '%' || $2 || '%')
      ORDER BY m.created_at DESC LIMIT $3 OFFSET $4`,
    [status ?? null, q || null, limit, offset],
  );
  res.json({ total: rows[0]?.total ?? 0, items: rows.map((m) => ({ ...merchantDto(m), owner: { name: m.owner_name, email: m.owner_email } })) });
});

const merchantDecision = z.object({
  decision: z.enum(['approve', 'reject', 'suspend']),
  reason: z.string().trim().max(300).optional(),
  commissionRate: z.number().min(0).max(0.5).optional(),
});

router.post('/merchants/:id/decision', requirePermission('merchants.manage'), validate(idParam, 'params'), validate(merchantDecision), async (req, res) => {
  const { decision, reason, commissionRate } = req.valid.body;
  if (decision !== 'approve' && !reason) throw badRequest('A reason is required');
  const status = { approve: 'approved', reject: 'rejected', suspend: 'suspended' }[decision];
  const m = await tx(async (db) => {
    const before = await one('SELECT status, owner_user_id, commission_rate FROM merchants WHERE id = $1 FOR UPDATE', [req.valid.params.id], db);
    if (!before) throw notFound('Merchant not found');
    const after = await one(
      `UPDATE merchants SET status = $2, commission_rate = coalesce($3, commission_rate),
              is_open = CASE WHEN $2 = 'approved' THEN is_open ELSE false END
        WHERE id = $1 RETURNING *, ST_Y(location::geometry) AS lat, ST_X(location::geometry) AS lng`,
      [req.valid.params.id, status, commissionRate ?? null],
      db,
    );
    await audit(db, {
      actorId: req.user.id, action: `merchant.${decision}`, entity: 'merchant', entityId: after.id,
      before: { status: before.status, commissionRate: before.commission_rate }, after: { status, reason, commissionRate }, ip: req.ip,
    });
    await notify(db, before.owner_user_id, decision === 'approve' ? 'Your store is approved' : `Store ${status}`,
      decision === 'approve' ? 'You can open your store and start taking orders.' : reason, { merchantId: after.id });
    return after;
  });
  res.json(merchantDto(m));
});

// ----- Jobs -------------------------------------------------------------------
const jobsQuery = paging.extend({
  status: z.enum(['pending_merchant', 'searching', 'assigned', 'arriving', 'arrived', 'in_progress', 'completed', 'cancelled', 'active']).optional(),
  type: jobType.optional(),
  q: z.string().trim().max(40).optional(),
});

router.get('/jobs', requirePermission('jobs.read_all'), validate(jobsQuery, 'query'), async (req, res) => {
  const { status, type, q, limit, offset } = req.valid.query;
  const where = ['true'];
  const params = [];
  if (status === 'active') where.push(`j.status NOT IN ('completed', 'cancelled')`);
  else if (status) { params.push(status); where.push(`j.status = $${params.length}`); }
  if (type) { params.push(type); where.push(`j.type = $${params.length}`); }
  if (q) { params.push(q); where.push(`(j.code ILIKE '%' || $${params.length} || '%' OR cu.full_name ILIKE '%' || $${params.length} || '%')`); }
  const rows = await listJobs(where.join(' AND '), params, { limit, offset });
  res.json({ items: rows.map((r) => toJobDto(r, 'staff')) });
});

router.get('/jobs/:id', requirePermission('jobs.read_all'), validate(idParam, 'params'), async (req, res) => {
  const row = await getJobRow(req.valid.params.id);
  if (!row) throw notFound('Job not found');
  const { rows: events } = await query(
    `SELECT e.status, e.data, e.created_at, u.full_name AS actor FROM job_events e LEFT JOIN users u ON u.id = e.actor_id
      WHERE e.job_id = $1 ORDER BY e.created_at`,
    [row.id],
  );
  res.json({ ...toJobDto(row, 'staff'), events });
});

router.post('/jobs/:id/cancel', requirePermission('jobs.manage'), validate(idParam, 'params'),
  validate(z.object({ reason: z.string().trim().min(2).max(300) })), async (req, res) => {
    const row = await transition(req.valid.params.id, 'cancelled', { id: req.user.id, kind: 'admin' }, { reason: req.valid.body.reason });
    await audit({ query }, { actorId: req.user.id, action: 'job.cancelled', entity: 'job', entityId: row.id, after: { reason: req.valid.body.reason }, ip: req.ip });
    res.json(toJobDto(row, 'staff'));
  });

// ----- Promotions -----------------------------------------------------------
const promoSchema = z.object({
  code: z.string().trim().min(3).max(40).regex(/^[A-Za-z0-9_-]+$/),
  description: z.string().trim().max(200).optional(),
  discountType: z.enum(['percent', 'fixed']),
  discountValue: z.number().int().positive(),
  maxDiscountCents: z.number().int().positive().optional(),
  minOrderCents: z.number().int().min(0).default(0),
  jobTypes: z.array(jobType).min(1).default(['ride', 'food', 'package']),
  validFrom: z.string().datetime().optional(),
  validTo: z.string().datetime().optional(),
  usageLimit: z.number().int().positive().optional(),
  perUserLimit: z.number().int().positive().default(1),
}).refine((p) => p.discountType !== 'percent' || p.discountValue <= 100, { message: 'Percent must be 1-100', path: ['discountValue'] });

const promoDto = (p) => ({
  id: p.id, code: p.code, description: p.description, discountType: p.discount_type, discountValue: p.discount_value,
  maxDiscountCents: p.max_discount_cents, minOrderCents: p.min_order_cents, jobTypes: p.job_types,
  validFrom: p.valid_from, validTo: p.valid_to, usageLimit: p.usage_limit, perUserLimit: p.per_user_limit,
  timesUsed: p.times_used, isActive: p.is_active,
});

router.get('/promos', requirePermission('promos.manage'), async (_req, res) => {
  const { rows } = await query('SELECT * FROM promo_codes ORDER BY created_at DESC');
  res.json({ items: rows.map(promoDto) });
});

router.post('/promos', requirePermission('promos.manage'), validate(promoSchema), async (req, res) => {
  const p = req.valid.body;
  const row = await one(
    `INSERT INTO promo_codes (code, description, discount_type, discount_value, max_discount_cents, min_order_cents,
                              job_types, valid_from, valid_to, usage_limit, per_user_limit, created_by)
     VALUES (upper($1), $2, $3, $4, $5, $6, $7::job_type[], coalesce($8::timestamptz, now()), $9, $10, $11, $12) RETURNING *`,
    [p.code, p.description ?? null, p.discountType, p.discountValue, p.maxDiscountCents ?? null, p.minOrderCents,
      p.jobTypes, p.validFrom ?? null, p.validTo ?? null, p.usageLimit ?? null, p.perUserLimit, req.user.id],
  );
  await audit({ query }, { actorId: req.user.id, action: 'promo.created', entity: 'promo', entityId: row.id, after: promoDto(row), ip: req.ip });
  res.status(201).json(promoDto(row));
});

const promoPatch = z.object({
  isActive: z.boolean().optional(),
  description: z.string().trim().max(200).optional(),
  validTo: z.string().datetime().nullable().optional(),
  usageLimit: z.number().int().positive().nullable().optional(),
});

router.patch('/promos/:id', requirePermission('promos.manage'), validate(idParam, 'params'), validate(promoPatch), async (req, res) => {
  const p = req.valid.body;
  const row = await one(
    `UPDATE promo_codes SET is_active = coalesce($2, is_active), description = coalesce($3, description),
            valid_to = CASE WHEN $4::boolean THEN $5::timestamptz ELSE valid_to END,
            usage_limit = CASE WHEN $6::boolean THEN $7::int ELSE usage_limit END
      WHERE id = $1 RETURNING *`,
    [req.valid.params.id, p.isActive ?? null, p.description ?? null, p.validTo !== undefined, p.validTo ?? null,
      p.usageLimit !== undefined, p.usageLimit ?? null],
  );
  if (!row) throw notFound('Promo not found');
  await audit({ query }, { actorId: req.user.id, action: 'promo.updated', entity: 'promo', entityId: row.id, after: p, ip: req.ip });
  res.json(promoDto(row));
});

// ----- Pricing --------------------------------------------------------------
const pricingDto = (r) => ({
  id: r.id, zoneId: r.zone_id, jobType: r.job_type, vehicleClass: r.vehicle_class,
  baseFareCents: r.base_fare_cents, perKmCents: r.per_km_cents, perMinuteCents: r.per_minute_cents,
  minimumFareCents: r.minimum_fare_cents, bookingFeeCents: r.booking_fee_cents, surgeCap: r.surge_cap, isActive: r.is_active,
});

router.get('/pricing', requirePermission('pricing.manage'), validate(z.object({ zoneId: uuid.optional() }), 'query'), async (req, res) => {
  const { rows } = await query(
    `SELECT * FROM pricing_rules WHERE ($1::uuid IS NULL OR zone_id = $1) ORDER BY zone_id, job_type, base_fare_cents`,
    [req.valid.query.zoneId ?? null],
  );
  res.json({ items: rows.map(pricingDto) });
});

const cents = z.number().int().min(0).max(100_000);
const pricingFields = {
  baseFareCents: cents, perKmCents: cents, perMinuteCents: cents, minimumFareCents: cents,
  bookingFeeCents: cents, surgeCap: z.number().min(1).max(9.9), isActive: z.boolean(),
};

router.post('/pricing', requirePermission('pricing.manage'),
  validate(z.object({ zoneId: uuid, jobType, vehicleClass, ...pricingFields, bookingFeeCents: cents.default(0), surgeCap: pricingFields.surgeCap.default(3), isActive: z.boolean().default(true) })),
  async (req, res) => {
    const p = req.valid.body;
    const row = await one(
      `INSERT INTO pricing_rules (zone_id, job_type, vehicle_class, base_fare_cents, per_km_cents, per_minute_cents,
                                  minimum_fare_cents, booking_fee_cents, surge_cap, is_active)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING *`,
      [p.zoneId, p.jobType, p.vehicleClass, p.baseFareCents, p.perKmCents, p.perMinuteCents, p.minimumFareCents, p.bookingFeeCents, p.surgeCap, p.isActive],
    );
    await audit({ query }, { actorId: req.user.id, action: 'pricing.created', entity: 'pricing_rule', entityId: row.id, after: pricingDto(row), ip: req.ip });
    res.status(201).json(pricingDto(row));
  });

router.patch('/pricing/:id', requirePermission('pricing.manage'), validate(idParam, 'params'), validate(z.object(pricingFields).partial()), async (req, res) => {
  const p = req.valid.body;
  const row = await tx(async (db) => {
    const before = await one('SELECT * FROM pricing_rules WHERE id = $1 FOR UPDATE', [req.valid.params.id], db);
    if (!before) throw notFound('Pricing rule not found');
    const after = await one(
      `UPDATE pricing_rules SET base_fare_cents = coalesce($2, base_fare_cents), per_km_cents = coalesce($3, per_km_cents),
              per_minute_cents = coalesce($4, per_minute_cents), minimum_fare_cents = coalesce($5, minimum_fare_cents),
              booking_fee_cents = coalesce($6, booking_fee_cents), surge_cap = coalesce($7, surge_cap), is_active = coalesce($8, is_active)
        WHERE id = $1 RETURNING *`,
      [before.id, p.baseFareCents ?? null, p.perKmCents ?? null, p.perMinuteCents ?? null, p.minimumFareCents ?? null,
        p.bookingFeeCents ?? null, p.surgeCap ?? null, p.isActive ?? null],
      db,
    );
    await audit(db, { actorId: req.user.id, action: 'pricing.updated', entity: 'pricing_rule', entityId: before.id, before: pricingDto(before), after: pricingDto(after), ip: req.ip });
    return after;
  });
  res.json(pricingDto(row));
});

// ----- Audit log ------------------------------------------------------------
router.get('/audit-logs', requirePermission('audit.read'), validate(paging.extend({ entity: z.string().max(40).optional() }), 'query'), async (req, res) => {
  const { entity, limit, offset } = req.valid.query;
  const { rows } = await query(
    `SELECT a.id, a.action, a.entity, a.entity_id, a.before, a.after, a.created_at, u.full_name AS actor
       FROM audit_logs a LEFT JOIN users u ON u.id = a.actor_id
      WHERE ($1::text IS NULL OR a.entity = $1)
      ORDER BY a.created_at DESC LIMIT $2 OFFSET $3`,
    [entity ?? null, limit, offset],
  );
  res.json({ items: rows });
});

export default router;
