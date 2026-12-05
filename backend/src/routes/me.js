import { Router } from 'express';
import { z } from 'zod';
import { latLngSql, one, pointSql, query } from '../db.js';
import { notFound } from '../lib/errors.js';
import { userDto } from '../lib/dto.js';
import { validate } from '../middleware/validate.js';
import { idParam, latitude, longitude } from './schemas.js';

const router = Router();

router.get('/', async (req, res) => {
  const user = await one('SELECT * FROM users WHERE id = $1', [req.user.id]);
  const [driver, merchant, rewards] = await Promise.all([
    one('SELECT verification_status, is_online, rating_avg, completed_jobs FROM drivers WHERE user_id = $1', [user.id]),
    one(
      `SELECT id, name, status, is_open FROM merchants
        WHERE owner_user_id = $1 OR id IN (SELECT merchant_id FROM merchant_members WHERE user_id = $1) LIMIT 1`,
      [user.id],
    ),
    one('SELECT points_balance, tier FROM reward_accounts WHERE user_id = $1', [user.id]),
  ]);
  res.json({
    user: userDto(user),
    permissions: req.user.permissions,
    driver: driver && {
      verificationStatus: driver.verification_status, isOnline: driver.is_online,
      rating: driver.rating_avg, completedJobs: driver.completed_jobs,
    },
    merchant: merchant && { id: merchant.id, name: merchant.name, status: merchant.status, isOpen: merchant.is_open },
    rewards: rewards && { points: rewards.points_balance, tier: rewards.tier },
  });
});

const profileSchema = z.object({
  fullName: z.string().trim().min(2).max(100).optional(),
  avatarUrl: z.string().url().max(500).nullable().optional(),
  themePref: z.enum(['system', 'light', 'dark']).optional(),
});

router.patch('/', validate(profileSchema), async (req, res) => {
  const b = req.valid.body;
  const user = await one(
    `UPDATE users SET full_name = coalesce($2, full_name),
                      avatar_url = CASE WHEN $3::boolean THEN $4 ELSE avatar_url END,
                      theme_pref = coalesce($5, theme_pref)
      WHERE id = $1 RETURNING *`,
    [req.user.id, b.fullName ?? null, b.avatarUrl !== undefined, b.avatarUrl ?? null, b.themePref ?? null],
  );
  res.json(userDto(user));
});

// Saved places ("Home", "Work") for one-tap booking.
router.get('/places', async (req, res) => {
  const { rows } = await query(
    `SELECT id, label, address, ${latLngSql('location', 'p')} FROM saved_places WHERE user_id = $1 ORDER BY created_at`,
    [req.user.id],
  );
  res.json({ items: rows.map((r) => ({ id: r.id, label: r.label, address: r.address, lat: r.p_lat, lng: r.p_lng })) });
});

const placeSchema = z.object({ label: z.string().trim().min(1).max(40), address: z.string().trim().min(1).max(300), lat: latitude, lng: longitude });

router.post('/places', validate(placeSchema), async (req, res) => {
  const { label, address, lat, lng } = req.valid.body;
  const row = await one(
    `INSERT INTO saved_places (user_id, label, address, location) VALUES ($1, $2, $3, ${pointSql(4, 5)}) RETURNING id`,
    [req.user.id, label, address, lat, lng],
  );
  res.status(201).json({ id: row.id, label, address, lat, lng });
});

router.delete('/places/:id', validate(idParam, 'params'), async (req, res) => {
  const { rowCount } = await query('DELETE FROM saved_places WHERE id = $1 AND user_id = $2', [req.valid.params.id, req.user.id]);
  if (!rowCount) throw notFound();
  res.status(204).end();
});

router.get('/notifications', async (req, res) => {
  const { rows } = await query(
    'SELECT id, title, body, data, read_at, created_at FROM notifications WHERE user_id = $1 ORDER BY created_at DESC LIMIT 50',
    [req.user.id],
  );
  res.json({ items: rows });
});

router.post('/notifications/:id/read', validate(idParam, 'params'), async (req, res) => {
  await query('UPDATE notifications SET read_at = now() WHERE id = $1 AND user_id = $2', [req.valid.params.id, req.user.id]);
  res.status(204).end();
});

export default router;
