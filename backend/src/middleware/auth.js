import { one } from '../db.js';
import { verifyAccessToken } from '../lib/tokens.js';
import { forbidden, unauthorized } from '../lib/errors.js';
import { can } from '../rbac/permissions.js';
import { permissionsForRole } from '../rbac/permissionStore.js';

/** Resolve the bearer token into req.user = { id, role, name, permissions }. */
export async function loadUserFromToken(token) {
  let payload;
  try {
    payload = verifyAccessToken(token);
  } catch {
    throw unauthorized('Your session has expired. Please sign in again.');
  }
  const user = await one('SELECT id, role_key, full_name, status FROM users WHERE id = $1', [payload.sub]);
  if (!user || user.status !== 'active') throw unauthorized('This account is not available');
  return { id: user.id, role: user.role_key, name: user.full_name, permissions: await permissionsForRole(user.role_key) };
}

export async function authenticate(req, _res, next) {
  const header = req.headers.authorization ?? '';
  if (!header.startsWith('Bearer ')) return next(unauthorized());
  req.user = await loadUserFromToken(header.slice(7));
  next();
}

/** Require every listed permission. */
export const requirePermission = (...required) => (req, _res, next) =>
  required.every((p) => can(req.user?.permissions, p)) ? next() : next(forbidden());

export const userCan = (req, permission) => can(req.user?.permissions, permission);
