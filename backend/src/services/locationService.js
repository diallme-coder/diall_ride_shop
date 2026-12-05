import { one, pointSql, query } from '../db.js';
import { forbidden } from '../lib/errors.js';
import { emitToJob, emitToOps } from '../realtime/bus.js';

/**
 * Store a driver's GPS fix and stream it to the rider following the job and to the ops live map.
 * The trail is only kept while the driver is on a job.
 */
export async function recordLocation(driverId, { lat, lng, heading, speedKmh }) {
  const h = Number.isFinite(heading) ? ((Math.round(heading) % 360) + 360) % 360 : null;
  const driver = await one(
    `UPDATE drivers SET current_location = ${pointSql(2, 3)}, heading = $4, last_seen_at = now()
      WHERE user_id = $1 AND verification_status = 'approved'
      RETURNING is_online`,
    [driverId, lat, lng, h],
  );
  if (!driver) throw forbidden('Your driver account is not approved yet');

  const active = await one(
    `SELECT id FROM jobs WHERE driver_id = $1 AND status IN ('assigned', 'arriving', 'arrived', 'in_progress')`,
    [driverId],
  );
  const payload = { driverId, lat, lng, heading: h, speedKmh: speedKmh ?? null, at: new Date().toISOString() };
  if (active) {
    await query(
      `INSERT INTO location_pings (driver_id, job_id, location, speed_kmh, heading)
       VALUES ($1, $2, ${pointSql(3, 4)}, $5, $6)`,
      [driverId, active.id, lat, lng, speedKmh ?? null, h],
    );
    emitToJob(active.id, 'driver:location', { ...payload, jobId: active.id });
  }
  if (driver.is_online) emitToOps('driver:location', { ...payload, busy: Boolean(active) });
  return { jobId: active?.id ?? null };
}
