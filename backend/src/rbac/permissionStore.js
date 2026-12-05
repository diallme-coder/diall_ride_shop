import { query } from '../db.js';

// Role grants change rarely; cache per role for a minute. Super Admin edits clear the cache on
// the instance that made them; other instances pick the change up within the TTL.
const TTL_MS = 60_000;
const cache = new Map();

export async function permissionsForRole(roleKey) {
  const hit = cache.get(roleKey);
  if (hit && Date.now() - hit.at < TTL_MS) return hit.permissions;
  const { rows } = await query('SELECT permission_key FROM role_permissions WHERE role_key = $1', [roleKey]);
  const permissions = rows.map((r) => r.permission_key);
  cache.set(roleKey, { permissions, at: Date.now() });
  return permissions;
}

export function invalidatePermissions() {
  cache.clear();
}
