import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { z } from 'zod';
import { config } from '../config.js';
import { one, query, tx } from '../db.js';
import { conflict, forbidden, unauthorized } from '../lib/errors.js';
import { hashPassword, verifyPassword } from '../lib/password.js';
import { hashToken, newRefreshToken, signAccessToken } from '../lib/tokens.js';
import { userDto } from '../lib/dto.js';
import { validate } from '../middleware/validate.js';
import { SELF_SERVICE_ROLES } from '../rbac/permissions.js';
import { permissionsForRole } from '../rbac/permissionStore.js';
import { phone } from './schemas.js';

const router = Router();
router.use(rateLimit({ windowMs: 15 * 60 * 1000, limit: 50, standardHeaders: 'draft-7', legacyHeaders: false }));

export async function issueTokens(db, user) {
  const refreshToken = newRefreshToken();
  await db.query(
    `INSERT INTO refresh_tokens (user_id, token_hash, expires_at) VALUES ($1, $2, now() + make_interval(days => $3))`,
    [user.id, hashToken(refreshToken), config.refreshTokenTtlDays],
  );
  return {
    accessToken: signAccessToken(user),
    refreshToken,
    user: userDto(user),
    permissions: await permissionsForRole(user.role_key),
  };
}

const registerSchema = z
  .object({
    fullName: z.string().trim().min(2).max(100),
    email: z.string().trim().toLowerCase().email().optional(),
    phone: phone.optional(),
    password: z.string().min(8, 'Use at least 8 characters').max(128),
    role: z.enum(SELF_SERVICE_ROLES).default('customer'),
  })
  .refine((d) => d.email || d.phone, { message: 'Enter an email or a phone number', path: ['email'] });

router.post('/register', validate(registerSchema), async (req, res) => {
  const { fullName, email, phone: phoneNumber, password, role } = req.valid.body;
  const passwordHash = await hashPassword(password);
  try {
    const session = await tx(async (db) => {
      const user = await one(
        `INSERT INTO users (role_key, full_name, email, phone, password_hash) VALUES ($1, $2, $3, $4, $5) RETURNING *`,
        [role, fullName, email ?? null, phoneNumber ?? null, passwordHash],
        db,
      );
      if (role === 'driver') await db.query('INSERT INTO drivers (user_id) VALUES ($1)', [user.id]);
      if (role !== 'merchant') await db.query('INSERT INTO reward_accounts (user_id) VALUES ($1)', [user.id]);
      return issueTokens(db, user);
    });
    res.status(201).json(session);
  } catch (err) {
    if (err.code === '23505') throw conflict('An account with this email or phone already exists');
    throw err;
  }
});

const loginSchema = z.object({ identifier: z.string().trim().min(3).max(200), password: z.string().min(1).max(128) });

router.post('/login', validate(loginSchema), async (req, res) => {
  const { identifier, password } = req.valid.body;
  const user = await one('SELECT * FROM users WHERE lower(email) = lower($1) OR phone = $1 LIMIT 1', [identifier]);
  if (!user || !(await verifyPassword(password, user.password_hash))) {
    throw unauthorized('Email/phone or password is incorrect');
  }
  if (user.status !== 'active') throw forbidden('This account is suspended. Please contact support.');
  await query('UPDATE users SET last_login_at = now() WHERE id = $1', [user.id]);
  res.json(await issueTokens({ query }, user));
});

const refreshSchema = z.object({ refreshToken: z.string().min(20).max(200) });

router.post('/refresh', validate(refreshSchema), async (req, res) => {
  const row = await one(
    `SELECT rt.*, u.status AS user_status FROM refresh_tokens rt JOIN users u ON u.id = rt.user_id WHERE rt.token_hash = $1`,
    [hashToken(req.valid.body.refreshToken)],
  );
  if (!row) throw unauthorized();
  if (row.revoked_at) {
    // A rotated token was reused: assume theft and end every session for this user.
    await query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [row.user_id]);
    throw unauthorized('Your session was ended for security. Please sign in again.');
  }
  if (new Date(row.expires_at) <= new Date() || row.user_status !== 'active') throw unauthorized();
  const session = await tx(async (db) => {
    await db.query('UPDATE refresh_tokens SET revoked_at = now() WHERE id = $1', [row.id]);
    const user = await one('SELECT * FROM users WHERE id = $1', [row.user_id], db);
    return issueTokens(db, user);
  });
  res.json(session);
});

router.post('/logout', validate(refreshSchema), async (req, res) => {
  await query('UPDATE refresh_tokens SET revoked_at = now() WHERE token_hash = $1 AND revoked_at IS NULL', [
    hashToken(req.valid.body.refreshToken),
  ]);
  res.status(204).end();
});

export default router;
