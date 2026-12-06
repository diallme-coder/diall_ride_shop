-- =====================================================================
-- SwiftRide — reference data (roles, permissions, launch zone, pricing,
-- platform settings). Safe to re-run. Accounts are created by
-- backend/scripts/bootstrap.js from environment variables, never here.
-- =====================================================================
BEGIN;

INSERT INTO permissions (key, description) VALUES
  ('users.read',       'View user accounts'),
  ('users.manage',     'Suspend / reactivate user accounts'),
  ('drivers.read',     'View drivers and their documents'),
  ('drivers.verify',   'Approve, reject or suspend drivers and documents'),
  ('merchants.read',   'View merchants'),
  ('merchants.manage', 'Approve, suspend and edit merchants'),
  ('jobs.read_all',    'View every ride and delivery'),
  ('jobs.manage',      'Cancel or reassign any ride and delivery'),
  ('analytics.read',   'View dashboards and analytics'),
  ('promos.manage',    'Create and edit promo codes'),
  ('pricing.manage',   'Edit pricing rules'),
  ('zones.manage',     'Create and edit service zones'),
  ('roles.manage',     'Edit roles and their permissions'),
  ('staff.manage',     'Create and manage admin / manager accounts'),
  ('settings.manage',  'Edit platform settings'),
  ('audit.read',       'View the audit log'),
  ('jobs.create',      'Book rides, order food, send packages'),
  ('jobs.fulfil',      'Accept and complete rides and deliveries as a driver'),
  ('merchant.operate', 'Run a store: menu, orders, insights'),
  ('ratings.create',   'Rate completed jobs'),
  ('rewards.use',      'Earn and redeem reward points')
ON CONFLICT (key) DO UPDATE SET description = EXCLUDED.description;

INSERT INTO roles (key, name, is_system) VALUES
  ('super_admin', 'Super Admin', true),
  ('admin',       'Admin',       true),
  ('manager',     'Manager',     true),
  ('merchant',    'Merchant',    true),
  ('driver',      'Driver',      true),
  ('customer',    'Customer',    true)
ON CONFLICT (key) DO NOTHING;

-- Default grants. Only inserted when a role has no grants yet, so edits
-- made by a Super Admin are never overwritten by a re-run.
INSERT INTO role_permissions (role_key, permission_key)
SELECT v.role_key, v.permission_key
  FROM (VALUES
    ('super_admin', '*'),
    ('admin', 'users.read'), ('admin', 'users.manage'), ('admin', 'drivers.read'),
    ('admin', 'drivers.verify'), ('admin', 'merchants.read'), ('admin', 'merchants.manage'),
    ('admin', 'jobs.read_all'), ('admin', 'jobs.manage'), ('admin', 'analytics.read'),
    ('admin', 'promos.manage'), ('admin', 'pricing.manage'), ('admin', 'audit.read'),
    ('manager', 'users.read'), ('manager', 'drivers.read'), ('manager', 'drivers.verify'),
    ('manager', 'merchants.read'), ('manager', 'jobs.read_all'), ('manager', 'analytics.read'),
    ('merchant', 'merchant.operate'), ('merchant', 'ratings.create'),
    ('driver', 'jobs.fulfil'), ('driver', 'ratings.create'), ('driver', 'rewards.use'),
    ('customer', 'jobs.create'), ('customer', 'ratings.create'), ('customer', 'rewards.use')
  ) AS v(role_key, permission_key)
 WHERE NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_key = v.role_key);

-- Service zones and their pricing live in migrations (002_guinea.sql: Grand Conakry + Guinée, GNF).

INSERT INTO platform_settings (key, value) VALUES
  ('commission',  '{"ride": 0.20, "package": 0.20, "food_delivery": 0.10}'),
  ('service_fee', '{"food_rate": 0.05, "food_min_cents": 2000}'),
  ('dispatch',    '{"search_radius_m": 5000, "offer_timeout_s": 20, "max_rounds": 5, "batch_size": 3}'),
  ('rewards',     '{"minor_per_point_earned": 1000, "minor_per_point_redeemed": 10, "min_redeem_points": 100}'),
  ('support',     '{"email": "support@swiftride.app", "phone": "+224 600 00 00 00"}')
ON CONFLICT (key) DO NOTHING;

COMMIT;
