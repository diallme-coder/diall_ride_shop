import { Server } from 'socket.io';
import { config } from '../config.js';
import { query } from '../db.js';
import { logger } from '../lib/logger.js';
import { isValidLatLng } from '../domain/geo.js';
import { loadUserFromToken } from '../middleware/auth.js';
import { can } from '../rbac/permissions.js';
import { getJobRow, toJobDto, viewerFor } from '../services/jobQueries.js';
import { recordLocation } from '../services/locationService.js';
import { attachIo } from './bus.js';

/**
 * Socket.IO server. Clients connect with { auth: { token: <access token> } }.
 *
 * client → server: job:subscribe {jobId}, job:unsubscribe {jobId}, ops:subscribe, driver:location {lat,lng,heading,speedKmh}
 * server → client: job:updated, job:offer, job:offer_closed, job:released, driver:location, merchant:order, account:updated
 */
export async function initRealtime(httpServer) {
  const io = new Server(httpServer, {
    cors: { origin: config.corsOrigins.includes('*') ? true : config.corsOrigins },
    pingInterval: 20_000,
  });

  if (config.redisUrl) {
    // Lets several API instances share rooms (horizontal scaling).
    const { createClient } = await import('redis');
    const { createAdapter } = await import('@socket.io/redis-adapter');
    const pub = createClient({ url: config.redisUrl });
    const sub = pub.duplicate();
    await Promise.all([pub.connect(), sub.connect()]);
    io.adapter(createAdapter(pub, sub));
    logger.info('Socket.IO using Redis adapter');
  }

  io.use(async (socket, next) => {
    try {
      socket.data.user = await loadUserFromToken(String(socket.handshake.auth?.token ?? ''));
      next();
    } catch (err) {
      next(new Error(err.message));
    }
  });

  io.on('connection', async (socket) => {
    const user = socket.data.user;
    socket.join(`user:${user.id}`);

    if (can(user.permissions, 'merchant.operate')) {
      const { rows } = await query(
        `SELECT id FROM merchants WHERE owner_user_id = $1 UNION SELECT merchant_id FROM merchant_members WHERE user_id = $1`,
        [user.id],
      );
      for (const r of rows) socket.join(`merchant:${r.id}`);
    }

    socket.on('job:subscribe', async ({ jobId } = {}, ack) => {
      try {
        const row = await getJobRow(jobId);
        const viewer = row && (await viewerFor(row, user, can(user.permissions, 'jobs.read_all')));
        if (!viewer) throw new Error('Job not found');
        socket.join(`job:${jobId}`);
        ack?.({ ok: true, job: toJobDto(row, viewer) });
      } catch (err) {
        ack?.({ ok: false, error: err.code === '22P02' ? 'Job not found' : err.message });
      }
    });

    socket.on('job:unsubscribe', ({ jobId } = {}) => socket.leave(`job:${jobId}`));

    socket.on('ops:subscribe', (_payload, ack) => {
      if (!can(user.permissions, 'jobs.read_all')) return ack?.({ ok: false, error: 'Not allowed' });
      socket.join('ops');
      ack?.({ ok: true });
    });

    socket.on('driver:location', async (data = {}, ack) => {
      if (!can(user.permissions, 'jobs.fulfil')) return ack?.({ ok: false, error: 'Not a driver' });
      const fix = { lat: Number(data.lat), lng: Number(data.lng), heading: Number(data.heading), speedKmh: Number(data.speedKmh) };
      if (!isValidLatLng(fix)) return ack?.({ ok: false, error: 'Invalid location' });
      if (!Number.isFinite(fix.speedKmh)) fix.speedKmh = undefined;
      try {
        ack?.({ ok: true, ...(await recordLocation(user.id, fix)) });
      } catch (err) {
        ack?.({ ok: false, error: err.message });
      }
    });
  });

  attachIo(io);
  return io;
}
