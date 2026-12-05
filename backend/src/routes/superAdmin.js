import { Router } from 'express';
import { z } from 'zod';
import { one, query, tx } from '../db.js';
import { badRequest, conflict, forbidden, notFound } from '../lib/errors.js';
import { audit } from '../lib/audit.js';
import { userDto } from '../lib/dto.js';
import { hashPassword } from '../lib/password.js';
import { requirePermission } from '../middleware/auth.js';
import { validate } from '../middleware/validate.js';
import { isValidGrant, SELF_SERVICE_ROLES } from '../rbac/permissions.js';
import { invalidatePermissions } from '../rbac/permissionStore.js';
import { clearSettingsCache, getSetting, SETTING_DEFAULTS } from '../services/settings.js';
import { idParam, phone } from './schemas.js';

const router = Router();

// ----- Roles & permissions --------------------------------------------------
router.get('/permissions', requirePermission('roles.manage'), async (_req, res) => {
  const { rows } = await query('SELECT key, description FROM permissions ORDER BY key');
  res.json({ items: rows });
});

router.get('/roles', requirePermission('roles.manage'), async (_req, res) => {
  const { rows } = await query(
    `SELECT r.key, r.name, r.description, r.is_system,
            coalesce(array_agg(rp.permission_key ORDER BY rp.permission_key) FILTER (WHERE rp.permission_key IS NOT NULL), '{}') AS permissions,
            (SELECT count(*) FROM users u WHERE u.role_key = r.key) AS user_count
       FROM roles r LEFT JOIN role_permissions rp ON rp.role_key = r.key
      GROUP BY r.key ORDER BY r.is_system DESC, r.key`,
  );
  res.json({
    items: rows.map((r) => ({
      key: r.key, name: r.name, description: r.description, isSystem: r.is_system, permissions: r.permissions, userCount: r.user_count,
    })),
  });
});

const grants = z.array(z.string().min(1).max(60)).max(60)
  .refine((list) => list.every(isValidGrant), { message: 'Unknown permission in list' })
  .refine((list) => !list.includes('*'), { message: 'Only the Super Admin role may hold every permission' });

const roleSchema = z.object({
  key: z.string().regex(/^[a-z][a-z0-9_]{1,39}$/, 'Use lowercase letters, digits and _'),
  name: z.string().trim().min(2).max(60),
  description: z.string().trim().max(200).optional(),
  permissions: grants.default([]),
});

async function writeGrants(db, roleKey, permissions) {
  await db.query('DELETE FROM role_permissions WHERE role_key = $1', [roleKey]);
  for (const p of new Set(permissions)) {
    await db.query('INSERT INTO role_permissions (role_key, permission_key) VALUES ($1, $2)', [roleKey, p]);
  }
}

router.post('/roles', requirePermission('roles.manage'), validate(roleSchema), async (req, res) => {
  const r = req.valid.body;
  await tx(async (db) => {
    await db.query('INSERT INTO roles (key, name, description) VALUES ($1, $2, $3)', [r.key, r.name, r.description ?? null]);
    await writeGrants(db, r.key, r.permissions);
    await audit(db, { actorId: req.user.id, action: 'role.created', entity: 'role', entityId: r.key, after: r, ip: req.ip });
  });
  invalidatePermissions();
  res.status(201).json({ ...r, isSystem: false, userCount: 0 });
});

router.put('/roles/:key/permissions', requirePermission('roles.manage'),
  validate(z.object({ key: z.string().max(40) }), 'params'), validate(z.object({ permissions: grants })), async (req, res) => {
    const { key } = req.valid.params;
    if (key === 'super_admin') throw forbidden('The Super Admin role always holds every permission');
    const role = await one('SELECT key FROM roles WHERE key = $1', [key]);
    if (!role) throw notFound('Role not found');
    await tx(async (db) => {
      const { rows: before } = await db.query('SELECT permission_key FROM role_permissions WHERE role_key = $1', [key]);
      await writeGrants(db, key, req.valid.body.permissions);
      await audit(db, {
        actorId: req.user.id, action: 'role.permissions_updated', entity: 'role', entityId: key,
        before: { permissions: before.map((b) => b.permission_key) }, after: { permissions: req.valid.body.permissions }, ip: req.ip,
      });
    });
    invalidatePermissions();
    res.json({ key, permissions: [...new Set(req.valid.body.permissions)] });
  });

router.delete('/roles/:key', requirePermission('roles.manage'), validate(z.object({ key: z.string().max(40) }), 'params'), async (req, res) => {
  const { key } = req.valid.params;
  const role = await one('SELECT is_system, (SELECT count(*) FROM users WHERE role_key = $1) AS users FROM roles WHERE key = $1', [key]);
  if (!role) throw notFound('Role not found');
  if (role.is_system) throw badRequest('Built-in roles cannot be deleted');
  if (role.users > 0) throw conflict(`Move the ${role.users} user(s) with this role to another role first`);
  await tx(async (db) => {
    await db.query('DELETE FROM roles WHERE key = $1', [key]);
    await audit(db, { actorId: req.user.id, action: 'role.deleted', entity: 'role', entityId: key, ip: req.ip });
  });
  invalidatePermissions();
  res.status(204).end();
});

// ----- Staff accounts (admins, managers, custom roles) ---------------------
router.get('/staff', requirePermission('staff.manage'), async (_req, res) => {
  const { rows } = await query(
    `SELECT u.* FROM users u WHERE NOT (u.role_key = ANY($1::text[])) ORDER BY u.created_at`,
    [SELF_SERVICE_ROLES],
  );
  res.json({ items: rows.map((u) => ({ ...userDto(u), lastLoginAt: u.last_login_at })) });
});

async function assertStaffRole(roleKey, actor) {
  if (SELF_SERVICE_ROLES.includes(roleKey)) throw badRequest('Customers, drivers and merchants sign up in their apps');
  const role = await one('SELECT key FROM roles WHERE key = $1', [roleKey]);
  if (!role) throw badRequest('Unknown role');
  if (roleKey === 'super_admin' && actor.role !== 'super_admin') throw forbidden('Only a Super Admin can create another Super Admin');
}

const staffSchema = z.object({
  fullName: z.string().trim().min(2).max(100),
  email: z.string().trim().toLowerCase().email(),
  phone: phone.optional(),
  password: z.string().min(12, 'Staff passwords need at least 12 characters').max(128),
  role: z.string().max(40),
});

router.post('/staff', requirePermission('staff.manage'), validate(staffSchema), async (req, res) => {
  const s = req.valid.body;
  await assertStaffRole(s.role, req.user);
  const user = await tx(async (db) => {
    const u = await one(
      `INSERT INTO users (role_key, full_name, email, phone, password_hash) VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [s.role, s.fullName, s.email, s.phone ?? null, await hashPassword(s.password)],
      db,
    );
    await audit(db, { actorId: req.user.id, action: 'staff.created', entity: 'user', entityId: u.id, after: { email: s.email, role: s.role }, ip: req.ip });
    return u;
  });
  res.status(201).json(userDto(user));
});

router.patch('/staff/:id', requirePermission('staff.manage'), validate(idParam, 'params'), validate(z.object({ role: z.string().max(40) })), async (req, res) => {
  const { id } = req.valid.params;
  if (id === req.user.id) throw badRequest('You cannot change your own role');
  await assertStaffRole(req.valid.body.role, req.user);
  const user = await tx(async (db) => {
    const before = await one('SELECT role_key FROM users WHERE id = $1 FOR UPDATE', [id], db);
    if (!before || SELF_SERVICE_ROLES.includes(before.role_key)) throw notFound('Staff member not found');
    if (before.role_key === 'super_admin' && req.user.role !== 'super_admin') throw forbidden();
    const after = await one('UPDATE users SET role_key = $2 WHERE id = $1 RETURNING *', [id, req.valid.body.role], db);
    await audit(db, { actorId: req.user.id, action: 'staff.role_changed', entity: 'user', entityId: id, before: { role: before.role_key }, after: { role: after.role_key }, ip: req.ip });
    return after;
  });
  res.json(userDto(user));
});

// ----- Service zones ----------------------------------------------------------
const ring = z.array(z.tuple([z.number().min(-180).max(180), z.number().min(-90).max(90)])).min(4)
  .refine((r) => r[0][0] === r.at(-1)[0] && r[0][1] === r.at(-1)[1], { message: 'The polygon must end where it starts' });

const zoneSchema = z.object({
  name: z.string().trim().min(2).max(80),
  city: z.string().trim().min(2).max(80),
  currency: z.string().length(3).toUpperCase().default('USD'),
  timezone: z.string().max(60).default('America/New_York'),
  polygon: ring, // [[lng, lat], ...] closed ring
});

const zoneDto = (z) => ({
  id: z.id, name: z.name, city: z.city, currency: z.currency, timezone: z.timezone, isActive: z.is_active,
  area: z.geojson ? JSON.parse(z.geojson) : undefined,
});

router.get('/zones', requirePermission('zones.manage'), async (_req, res) => {
  const { rows } = await query('SELECT *, ST_AsGeoJSON(area) AS geojson FROM service_zones ORDER BY name');
  res.json({ items: rows.map(zoneDto) });
});

router.post('/zones', requirePermission('zones.manage'), validate(zoneSchema), async (req, res) => {
  const z = req.valid.body;
  const wkt = `SRID=4326;MULTIPOLYGON(((${z.polygon.map(([lng, lat]) => `${lng} ${lat}`).join(', ')})))`;
  const row = await tx(async (db) => {
    const zone = await one(
      `INSERT INTO service_zones (name, city, currency, timezone, area) VALUES ($1, $2, $3, $4, ST_GeogFromText($5))
       RETURNING *, ST_AsGeoJSON(area) AS geojson`,
      [z.name, z.city, z.currency, z.timezone, wkt],
      db,
    );
    await audit(db, { actorId: req.user.id, action: 'zone.created', entity: 'zone', entityId: zone.id, after: { name: z.name, city: z.city }, ip: req.ip });
    return zone;
  });
  res.status(201).json(zoneDto(row));
});

router.patch('/zones/:id', requirePermission('zones.manage'), validate(idParam, 'params'),
  validate(z.object({ name: z.string().trim().min(2).max(80).optional(), isActive: z.boolean().optional() })), async (req, res) => {
    const row = await one(
      `UPDATE service_zones SET name = coalesce($2, name), is_active = coalesce($3, is_active)
        WHERE id = $1 RETURNING *, ST_AsGeoJSON(area) AS geojson`,
      [req.valid.params.id, req.valid.body.name ?? null, req.valid.body.isActive ?? null],
    );
    if (!row) throw notFound('Zone not found');
    await audit({ query }, { actorId: req.user.id, action: 'zone.updated', entity: 'zone', entityId: row.id, after: req.valid.body, ip: req.ip });
    res.json(zoneDto(row));
  });

// ----- Platform settings ------------------------------------------------------
router.get('/settings', requirePermission('settings.manage'), async (_req, res) => {
  const entries = await Promise.all(Object.keys(SETTING_DEFAULTS).map(async (key) => [key, await getSetting(key)]));
  res.json(Object.fromEntries(entries));
});

router.put('/settings/:key', requirePermission('settings.manage'),
  validate(z.object({ key: z.enum(Object.keys(SETTING_DEFAULTS)) }), 'params'),
  validate(z.object({ value: z.record(z.union([z.number(), z.string(), z.boolean()])) })), async (req, res) => {
    const { key } = req.valid.params;
    const allowed = Object.keys(SETTING_DEFAULTS[key]);
    const unknown = Object.keys(req.valid.body.value).filter((k) => !allowed.includes(k));
    if (unknown.length) throw badRequest(`Unknown fields for ${key}: ${unknown.join(', ')}`);
    const before = await getSetting(key);
    const value = { ...before, ...req.valid.body.value };
    await tx(async (db) => {
      await db.query(
        `INSERT INTO platform_settings (key, value, updated_by, updated_at) VALUES ($1, $2, $3, now())
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by, updated_at = now()`,
        [key, value, req.user.id],
      );
      await audit(db, { actorId: req.user.id, action: 'settings.updated', entity: 'setting', entityId: key, before, after: value, ip: req.ip });
    });
    clearSettingsCache();
    res.json({ key, value });
  });

export default router;
