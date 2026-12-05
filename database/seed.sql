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

-- Launch zone: New York City (approximate bounding area of the five boroughs).
INSERT INTO service_zones (id, name, city, currency, timezone, area)
VALUES ('00000000-0000-4000-8000-000000000001', 'New York City', 'New York', 'USD', 'America/New_York',
        ST_GeogFromText('SRID=4326;MULTIPOLYGON(((-74.26 40.49, -73.70 40.49, -73.70 40.92, -74.26 40.92, -74.26 40.49)))'))
ON CONFLICT (id) DO NOTHING;

INSERT INTO pricing_rules (zone_id, job_type, vehicle_class, base_fare_cents, per_km_cents,
                           per_minute_cents, minimum_fare_cents, booking_fee_cents, surge_cap)
SELECT '00000000-0000-4000-8000-000000000001', v.job_type::job_type, v.vehicle_class::vehicle_class,
       v.base, v.km, v.min, v.minimum, v.fee, v.cap
  FROM (VALUES
    ('ride',    'economy', 250, 110, 35,  800, 250, 3.0),
    ('ride',    'comfort', 350, 150, 45, 1100, 250, 3.0),
    ('ride',    'xl',      450, 190, 55, 1400, 250, 3.0),
    ('package', 'bike',    300,  90, 10,  700, 100, 2.0),
    ('package', 'economy', 400, 110, 20,  900, 100, 2.0),
    ('package', 'van',     900, 180, 40, 2500, 200, 2.0),
    ('food',    'bike',    199,  60,  0,  299,   0, 2.0),
    ('food',    'economy', 249,  70,  0,  349,   0, 2.0)
  ) AS v(job_type, vehicle_class, base, km, min, minimum, fee, cap)
ON CONFLICT (zone_id, job_type, vehicle_class) DO NOTHING;

INSERT INTO platform_settings (key, value) VALUES
  ('commission',  '{"ride": 0.20, "package": 0.20, "food_delivery": 0.10}'),
  ('service_fee', '{"food_rate": 0.05, "food_min_cents": 99}'),
  ('dispatch',    '{"search_radius_m": 5000, "offer_timeout_s": 20, "max_rounds": 5, "batch_size": 3}'),
  ('rewards',     '{"points_per_dollar": 1, "cents_per_point": 1, "min_redeem_points": 100}'),
  ('support',     '{"email": "support@swiftride.app", "phone": "+1-000-000-0000"}')
ON CONFLICT (key) DO NOTHING;

COMMIT;
