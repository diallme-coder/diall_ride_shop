// Single source of truth for the default permission catalogue and role grants.
// database/seed.sql mirrors this file; tests/rbac.test.js keeps them in sync.

export const PERMISSIONS = Object.freeze({
  'users.read': 'View user accounts',
  'users.manage': 'Suspend / reactivate user accounts',
  'drivers.read': 'View drivers and their documents',
  'drivers.verify': 'Approve, reject or suspend drivers and documents',
  'merchants.read': 'View merchants',
  'merchants.manage': 'Approve, suspend and edit merchants',
  'jobs.read_all': 'View every ride and delivery',
  'jobs.manage': 'Cancel or reassign any ride and delivery',
  'analytics.read': 'View dashboards and analytics',
  'promos.manage': 'Create and edit promo codes',
  'pricing.manage': 'Edit pricing rules',
  'zones.manage': 'Create and edit service zones',
  'roles.manage': 'Edit roles and their permissions',
  'staff.manage': 'Create and manage admin / manager accounts',
  'settings.manage': 'Edit platform settings',
  'audit.read': 'View the audit log',
  'jobs.create': 'Book rides, order food, send packages',
  'jobs.fulfil': 'Accept and complete rides and deliveries as a driver',
  'merchant.operate': 'Run a store: menu, orders, insights',
  'ratings.create': 'Rate completed jobs',
  'rewards.use': 'Earn and redeem reward points',
});

export const SYSTEM_ROLES = Object.freeze({
  super_admin: { name: 'Super Admin', permissions: ['*'] },
  admin: {
    name: 'Admin',
    permissions: [
      'users.read', 'users.manage', 'drivers.read', 'drivers.verify', 'merchants.read',
      'merchants.manage', 'jobs.read_all', 'jobs.manage', 'analytics.read', 'promos.manage',
      'pricing.manage', 'audit.read',
    ],
  },
  manager: {
    name: 'Manager',
    permissions: ['users.read', 'drivers.read', 'drivers.verify', 'merchants.read', 'jobs.read_all', 'analytics.read'],
  },
  merchant: { name: 'Merchant', permissions: ['merchant.operate', 'ratings.create'] },
  driver: { name: 'Driver', permissions: ['jobs.fulfil', 'ratings.create', 'rewards.use'] },
  customer: { name: 'Customer', permissions: ['jobs.create', 'ratings.create', 'rewards.use'] },
});

/** Roles a person may pick for themselves at sign-up. Staff roles are created by a Super Admin. */
export const SELF_SERVICE_ROLES = Object.freeze(['customer', 'driver', 'merchant']);

/** Roles that may sign in to the Admin console. */
export const STAFF_ROLES = Object.freeze(['super_admin', 'admin', 'manager']);

/**
 * True when `granted` (a list of permission keys or wildcards) covers `required`.
 * Supports exact keys, '*' (everything) and 'prefix.*' (everything under prefix).
 */
export function can(granted, required) {
  if (!Array.isArray(granted) || typeof required !== 'string' || required.length === 0) return false;
  for (const g of granted) {
    if (g === '*' || g === required) return true;
    if (g.endsWith('.*') && required.startsWith(g.slice(0, -1))) return true;
  }
  return false;
}

/** A permission or wildcard is valid if it is '*', a known key, or 'prefix.*' for a known prefix. */
export function isValidGrant(grant) {
  if (grant === '*') return true;
  if (Object.hasOwn(PERMISSIONS, grant)) return true;
  if (grant.endsWith('.*')) {
    const prefix = grant.slice(0, -1);
    return Object.keys(PERMISSIONS).some((k) => k.startsWith(prefix));
  }
  return false;
}
