import { Router } from 'express';
import { z } from 'zod';
import { one, pointSql, query, tx } from '../db.js';
import { forbidden, notFound, unprocessable } from '../lib/errors.js';
import { missingDocuments } from '../domain/dispatch.js';
import { requirePermission } from '../middleware/auth.js';
import { validate } from '../middleware/validate.js';
import { acceptOffer, declineOffer, pendingOffers } from '../services/dispatchService.js';
import { transition } from '../services/jobService.js';
import { listJobs, toJobDto } from '../services/jobQueries.js';
import { recordLocation } from '../services/locationService.js';
import { idParam, latitude, longitude, paging, vehicleClass } from './schemas.js';

const router = Router();
router.use(requirePermission('jobs.fulfil'));

const ACTIVE = `('assigned', 'arriving', 'arrived', 'in_progress')`;

async function driverProfile(userId) {
  const driver = await one(
    `SELECT d.*, u.full_name, u.email, u.phone, u.avatar_url,
            ST_Y(d.current_location::geometry) AS lat, ST_X(d.current_location::geometry) AS lng
       FROM drivers d JOIN users u ON u.id = d.user_id WHERE d.user_id = $1`,
    [userId],
  );
  if (!driver) throw notFound('Driver profile not found');
  const [vehicle, { rows: documents }, today] = await Promise.all([
    one('SELECT * FROM vehicles WHERE driver_id = $1 AND is_active', [userId]),
    query(
      `SELECT DISTINCT ON (doc_type) id, doc_type, file_url, expires_at, status, notes, uploaded_at
         FROM driver_documents WHERE driver_id = $1 ORDER BY doc_type, uploaded_at DESC`,
      [userId],
    ),
    one(
      `SELECT coalesce(sum(net_cents), 0) AS net_cents, count(*) AS jobs
         FROM driver_earnings WHERE driver_id = $1 AND created_at >= date_trunc('day', now())`,
      [userId],
    ),
  ]);
  return {
    id: driver.user_id,
    fullName: driver.full_name,
    email: driver.email,
    phone: driver.phone,
    avatarUrl: driver.avatar_url,
    verificationStatus: driver.verification_status,
    rejectionReason: driver.rejection_reason,
    isOnline: driver.is_online,
    location: driver.lat != null ? { lat: driver.lat, lng: driver.lng } : null,
    rating: driver.rating_avg,
    ratingCount: driver.rating_count,
    completedJobs: driver.completed_jobs,
    acceptanceRate: driver.offers_received ? Math.round((driver.offers_accepted / driver.offers_received) * 100) : null,
    vehicle: vehicle && {
      id: vehicle.id, vehicleClass: vehicle.vehicle_class, make: vehicle.make, model: vehicle.model,
      year: vehicle.year, color: vehicle.color, plateNumber: vehicle.plate_number,
    },
    documents: documents.map((d) => ({
      id: d.id, docType: d.doc_type, fileUrl: d.file_url, expiresAt: d.expires_at,
      status: d.status, notes: d.notes, uploadedAt: d.uploaded_at,
    })),
    missingDocuments: missingDocuments(documents),
    today: { netCents: today.net_cents, jobs: today.jobs },
  };
}

router.get('/profile', async (req, res) => res.json(await driverProfile(req.user.id)));

const vehicleSchema = z.object({
  vehicleClass,
  make: z.string().trim().min(1).max(40),
  model: z.string().trim().min(1).max(40),
  year: z.number().int().min(1990).max(2100).optional(),
  color: z.string().trim().max(30).optional(),
  plateNumber: z.string().trim().min(2).max(15),
});

/** Changing vehicle sends an approved driver back to review: the new car must be checked. */
router.put('/vehicle', validate(vehicleSchema), async (req, res) => {
  const v = req.valid.body;
  await tx(async (db) => {
    await db.query('UPDATE vehicles SET is_active = false WHERE driver_id = $1 AND is_active', [req.user.id]);
    await db.query(
      `INSERT INTO vehicles (driver_id, vehicle_class, make, model, year, color, plate_number)
       VALUES ($1, $2, $3, $4, $5, $6, $7)`,
      [req.user.id, v.vehicleClass, v.make, v.model, v.year ?? null, v.color ?? null, v.plateNumber],
    );
    await db.query(
      `UPDATE drivers SET verification_status = 'pending', is_online = false
        WHERE user_id = $1 AND verification_status IN ('approved', 'rejected')`,
      [req.user.id],
    );
  });
  res.json(await driverProfile(req.user.id));
});

const documentSchema = z.object({
  docType: z.enum(['drivers_license', 'vehicle_registration', 'insurance', 'tlc_license', 'background_check', 'profile_photo']),
  fileUrl: z.string().url().max(1000),
  expiresAt: z.string().date().optional(),
});

router.post('/documents', validate(documentSchema), async (req, res) => {
  const d = req.valid.body;
  await query(
    'INSERT INTO driver_documents (driver_id, doc_type, file_url, expires_at) VALUES ($1, $2, $3, $4)',
    [req.user.id, d.docType, d.fileUrl, d.expiresAt ?? null],
  );
  await query(`UPDATE drivers SET verification_status = 'pending' WHERE user_id = $1 AND verification_status = 'rejected'`, [req.user.id]);
  res.status(201).json(await driverProfile(req.user.id));
});

const availabilitySchema = z.object({ online: z.boolean(), lat: latitude.optional(), lng: longitude.optional() });

router.patch('/availability', validate(availabilitySchema), async (req, res) => {
  const { online, lat, lng } = req.valid.body;
  if (online) {
    const profile = await driverProfile(req.user.id);
    if (profile.verificationStatus !== 'approved') {
      throw forbidden(
        profile.verificationStatus === 'suspended'
          ? 'Your account is suspended. Please contact support.'
          : 'Your account is still being reviewed. You can go online once an admin approves your documents.',
      );
    }
    if (!profile.vehicle) throw unprocessable('Add your vehicle before going online');
    if (lat == null || lng == null) throw unprocessable('Your location is needed to go online');
    await query(
      `UPDATE drivers SET is_online = true, current_location = ${pointSql(2, 3)}, last_seen_at = now() WHERE user_id = $1`,
      [req.user.id, lat, lng],
    );
  } else {
    const busy = await one(`SELECT code FROM jobs WHERE driver_id = $1 AND status IN ${ACTIVE}`, [req.user.id]);
    if (busy) throw unprocessable(`Finish job ${busy.code} before going offline`);
    await query('UPDATE drivers SET is_online = false WHERE user_id = $1', [req.user.id]);
  }
  res.json({ online });
});

const locationSchema = z.object({
  lat: latitude, lng: longitude,
  heading: z.number().min(0).max(360).optional(),
  speedKmh: z.number().min(0).max(300).optional(),
});

router.post('/location', validate(locationSchema), async (req, res) => {
  res.json(await recordLocation(req.user.id, req.valid.body));
});

router.get('/offers', async (req, res) => {
  const rows = await pendingOffers(req.user.id);
  res.json({
    items: rows.map((r) => ({
      offerId: r.offer_id, jobId: r.job_id, type: r.type, vehicleClass: r.vehicle_class,
      pickupAddress: r.pickup_address, dropoffAddress: r.dropoff_address,
      distanceToPickupM: r.distance_m, tripDistanceM: r.trip_distance_m, tripDurationS: r.duration_s,
      currency: r.currency, expiresAt: r.expires_at,
    })),
  });
});

router.post('/offers/:id/accept', validate(idParam, 'params'), async (req, res) => {
  res.json(await acceptOffer(req.valid.params.id, req.user.id));
});

router.post('/offers/:id/decline', validate(idParam, 'params'), async (req, res) => {
  await declineOffer(req.valid.params.id, req.user.id);
  res.status(204).end();
});

router.get('/jobs/active', async (req, res) => {
  const [row] = await listJobs(`j.driver_id = $1 AND j.status IN ${ACTIVE}`, [req.user.id], { limit: 1 });
  res.json({ job: row ? toJobDto(row, 'driver') : null });
});

router.get('/jobs', validate(paging, 'query'), async (req, res) => {
  const rows = await listJobs(`j.driver_id = $1`, [req.user.id], req.valid.query);
  res.json({ items: rows.map((r) => toJobDto(r, 'driver')) });
});

const statusSchema = z.object({
  status: z.enum(['arriving', 'arrived', 'in_progress', 'completed', 'searching', 'cancelled']),
  deliveryPin: z.string().regex(/^\d{4}$/).optional(),
  reason: z.string().trim().max(300).optional(),
});

router.post('/jobs/:id/status', validate(idParam, 'params'), validate(statusSchema), async (req, res) => {
  const { status, deliveryPin, reason } = req.valid.body;
  const row = await transition(req.valid.params.id, status, { id: req.user.id, kind: 'driver' }, { deliveryPin, reason });
  // After releasing a job the driver is no longer attached to it.
  res.json(status === 'searching' ? { released: true } : toJobDto(row, 'driver'));
});

const earningsSchema = z.object({ days: z.coerce.number().int().min(1).max(90).default(7) });

router.get('/earnings', validate(earningsSchema, 'query'), async (req, res) => {
  const { days } = req.valid.query;
  const { rows } = await query(
    `SELECT date_trunc('day', e.created_at)::date AS day, count(*) AS jobs,
            sum(e.gross_cents) AS gross_cents, sum(e.commission_cents) AS commission_cents, sum(e.net_cents) AS net_cents
       FROM driver_earnings e
      WHERE e.driver_id = $1 AND e.created_at >= current_date - ($2::int - 1)
      GROUP BY 1 ORDER BY 1`,
    [req.user.id, days],
  );
  const totals = rows.reduce(
    (t, r) => ({ jobs: t.jobs + r.jobs, grossCents: t.grossCents + r.gross_cents, netCents: t.netCents + r.net_cents }),
    { jobs: 0, grossCents: 0, netCents: 0 },
  );
  res.json({
    days,
    totals,
    daily: rows.map((r) => ({ day: r.day, jobs: r.jobs, grossCents: r.gross_cents, commissionCents: r.commission_cents, netCents: r.net_cents })),
  });
});

export default router;
