-- =====================================================================
-- SwiftRide — core schema (PostgreSQL 15+ with PostGIS 3+)
-- One "job" model powers rides, food delivery and package delivery.
-- =====================================================================
BEGIN;

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- gen_random_uuid() on older PG

-- ---------------------------------------------------------------------
-- Enumerations
-- ---------------------------------------------------------------------
CREATE TYPE job_type            AS ENUM ('ride', 'food', 'package');
CREATE TYPE job_status          AS ENUM ('pending_merchant', 'searching', 'assigned', 'arriving',
                                         'arrived', 'in_progress', 'completed', 'cancelled');
CREATE TYPE merchant_order_status AS ENUM ('placed', 'accepted', 'preparing', 'ready', 'picked_up', 'rejected');
CREATE TYPE vehicle_class       AS ENUM ('bike', 'economy', 'comfort', 'xl', 'van');
CREATE TYPE verification_status AS ENUM ('pending', 'approved', 'rejected', 'suspended');
CREATE TYPE document_type       AS ENUM ('drivers_license', 'vehicle_registration', 'insurance',
                                         'tlc_license', 'background_check', 'profile_photo');
CREATE TYPE payment_status      AS ENUM ('pending', 'authorized', 'paid', 'refunded', 'failed');
CREATE TYPE payment_method      AS ENUM ('cash', 'card', 'wallet');
CREATE TYPE offer_response      AS ENUM ('pending', 'accepted', 'declined', 'expired');
CREATE TYPE package_size        AS ENUM ('small', 'medium', 'large');
CREATE TYPE rating_target       AS ENUM ('driver', 'customer', 'merchant');
CREATE TYPE reward_tier         AS ENUM ('bronze', 'silver', 'gold', 'platinum');
CREATE TYPE discount_type       AS ENUM ('percent', 'fixed');
CREATE TYPE account_status      AS ENUM ('active', 'suspended', 'deleted');

-- ---------------------------------------------------------------------
-- Shared trigger: keep updated_at current
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------------
-- Roles & permissions (editable by Super Admin)
-- ---------------------------------------------------------------------
CREATE TABLE roles (
  key          text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]{1,39}$'),
  name         text NOT NULL,
  description  text,
  is_system    boolean NOT NULL DEFAULT false,   -- system roles cannot be deleted
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE permissions (
  key          text PRIMARY KEY,                 -- e.g. 'drivers.verify'
  description  text NOT NULL
);

CREATE TABLE role_permissions (
  role_key       text NOT NULL REFERENCES roles(key) ON DELETE CASCADE,
  permission_key text NOT NULL,                  -- a permission key or wildcard ('drivers.*', '*')
  PRIMARY KEY (role_key, permission_key)
);

-- ---------------------------------------------------------------------
-- Users & auth
-- ---------------------------------------------------------------------
CREATE TABLE users (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  role_key       text NOT NULL REFERENCES roles(key),
  full_name      text NOT NULL,
  email          text UNIQUE,
  phone          text UNIQUE,
  password_hash  text NOT NULL,
  avatar_url     text,
  theme_pref     text NOT NULL DEFAULT 'system' CHECK (theme_pref IN ('system', 'light', 'dark')),
  status         account_status NOT NULL DEFAULT 'active',
  last_login_at  timestamptz,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CHECK (email IS NOT NULL OR phone IS NOT NULL)
);
CREATE INDEX users_role_idx ON users (role_key);
CREATE UNIQUE INDEX users_email_lower_idx ON users (lower(email));
CREATE TRIGGER users_updated_at BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE refresh_tokens (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash  text NOT NULL UNIQUE,
  expires_at  timestamptz NOT NULL,
  revoked_at  timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX refresh_tokens_user_idx ON refresh_tokens (user_id);

CREATE TABLE saved_places (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  label       text NOT NULL,
  address     text NOT NULL,
  location    geography(Point, 4326) NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX saved_places_user_idx ON saved_places (user_id);

-- ---------------------------------------------------------------------
-- Geography & pricing
-- ---------------------------------------------------------------------
CREATE TABLE service_zones (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name        text NOT NULL,
  city        text NOT NULL,
  currency    char(3) NOT NULL DEFAULT 'USD',
  timezone    text NOT NULL DEFAULT 'America/New_York',
  area        geography(MultiPolygon, 4326) NOT NULL,
  is_active   boolean NOT NULL DEFAULT true,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX service_zones_area_gix ON service_zones USING gist (area);
CREATE TRIGGER service_zones_updated_at BEFORE UPDATE ON service_zones FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE pricing_rules (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  zone_id             uuid NOT NULL REFERENCES service_zones(id) ON DELETE CASCADE,
  job_type            job_type NOT NULL,
  vehicle_class       vehicle_class NOT NULL,
  base_fare_cents     integer NOT NULL CHECK (base_fare_cents >= 0),
  per_km_cents        integer NOT NULL CHECK (per_km_cents >= 0),
  per_minute_cents    integer NOT NULL CHECK (per_minute_cents >= 0),
  minimum_fare_cents  integer NOT NULL CHECK (minimum_fare_cents >= 0),
  booking_fee_cents   integer NOT NULL DEFAULT 0 CHECK (booking_fee_cents >= 0),
  surge_cap           numeric(3,1) NOT NULL DEFAULT 3.0 CHECK (surge_cap >= 1.0),
  is_active           boolean NOT NULL DEFAULT true,
  updated_at          timestamptz NOT NULL DEFAULT now(),
  UNIQUE (zone_id, job_type, vehicle_class)
);
CREATE TRIGGER pricing_rules_updated_at BEFORE UPDATE ON pricing_rules FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ---------------------------------------------------------------------
-- Drivers, vehicles, verification
-- ---------------------------------------------------------------------
CREATE TABLE drivers (
  user_id              uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  verification_status  verification_status NOT NULL DEFAULT 'pending',
  rejection_reason     text,
  reviewed_by          uuid REFERENCES users(id),
  reviewed_at          timestamptz,
  zone_id              uuid REFERENCES service_zones(id),
  is_online            boolean NOT NULL DEFAULT false,
  current_location     geography(Point, 4326),
  heading              smallint CHECK (heading BETWEEN 0 AND 359),
  last_seen_at         timestamptz,
  rating_avg           numeric(3,2) NOT NULL DEFAULT 5.00,
  rating_count         integer NOT NULL DEFAULT 0,
  completed_jobs       integer NOT NULL DEFAULT 0,
  offers_received      integer NOT NULL DEFAULT 0,
  offers_accepted      integer NOT NULL DEFAULT 0,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT is_online OR verification_status = 'approved')
);
CREATE INDEX drivers_online_location_gix ON drivers USING gist (current_location) WHERE is_online;
CREATE INDEX drivers_verification_idx ON drivers (verification_status);
CREATE TRIGGER drivers_updated_at BEFORE UPDATE ON drivers FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE vehicles (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id      uuid NOT NULL REFERENCES drivers(user_id) ON DELETE CASCADE,
  vehicle_class  vehicle_class NOT NULL,
  make           text NOT NULL,
  model          text NOT NULL,
  year           smallint CHECK (year BETWEEN 1990 AND 2100),
  color          text,
  plate_number   text NOT NULL,
  is_active      boolean NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX vehicles_one_active_per_driver ON vehicles (driver_id) WHERE is_active;
CREATE UNIQUE INDEX vehicles_plate_idx ON vehicles (upper(plate_number));

CREATE TABLE driver_documents (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id    uuid NOT NULL REFERENCES drivers(user_id) ON DELETE CASCADE,
  doc_type     document_type NOT NULL,
  file_url     text NOT NULL,
  expires_at   date,
  status       verification_status NOT NULL DEFAULT 'pending',
  notes        text,
  reviewed_by  uuid REFERENCES users(id),
  reviewed_at  timestamptz,
  uploaded_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX driver_documents_driver_idx ON driver_documents (driver_id, doc_type);
CREATE INDEX driver_documents_pending_idx ON driver_documents (uploaded_at) WHERE status = 'pending';

-- ---------------------------------------------------------------------
-- Merchants & menus
-- ---------------------------------------------------------------------
CREATE TABLE merchants (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id     uuid NOT NULL REFERENCES users(id),
  zone_id           uuid REFERENCES service_zones(id),
  name              text NOT NULL,
  description       text,
  cuisines          text[] NOT NULL DEFAULT '{}',
  phone             text,
  address           text NOT NULL,
  location          geography(Point, 4326) NOT NULL,
  logo_url          text,
  cover_url         text,
  status            verification_status NOT NULL DEFAULT 'pending',
  is_open           boolean NOT NULL DEFAULT false,
  prep_time_min     smallint NOT NULL DEFAULT 20 CHECK (prep_time_min BETWEEN 1 AND 180),
  commission_rate   numeric(4,3) NOT NULL DEFAULT 0.150 CHECK (commission_rate BETWEEN 0 AND 0.5),
  rating_avg        numeric(3,2) NOT NULL DEFAULT 5.00,
  rating_count      integer NOT NULL DEFAULT 0,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX merchants_location_gix ON merchants USING gist (location);
CREATE INDEX merchants_owner_idx ON merchants (owner_user_id);
CREATE INDEX merchants_cuisines_gin ON merchants USING gin (cuisines);
CREATE TRIGGER merchants_updated_at BEFORE UPDATE ON merchants FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE merchant_members (
  merchant_id  uuid NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
  user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  member_role  text NOT NULL DEFAULT 'staff' CHECK (member_role IN ('owner', 'manager', 'staff')),
  PRIMARY KEY (merchant_id, user_id)
);

CREATE TABLE menu_categories (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id  uuid NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
  name         text NOT NULL,
  sort_order   integer NOT NULL DEFAULT 0
);
CREATE INDEX menu_categories_merchant_idx ON menu_categories (merchant_id, sort_order);

CREATE TABLE menu_items (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id   uuid NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
  category_id   uuid REFERENCES menu_categories(id) ON DELETE SET NULL,
  name          text NOT NULL,
  description   text,
  price_cents   integer NOT NULL CHECK (price_cents >= 0),
  image_url     text,
  is_available  boolean NOT NULL DEFAULT true,
  sort_order    integer NOT NULL DEFAULT 0,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX menu_items_merchant_idx ON menu_items (merchant_id, category_id, sort_order);
CREATE TRIGGER menu_items_updated_at BEFORE UPDATE ON menu_items FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ---------------------------------------------------------------------
-- Promotions (referenced by jobs)
-- ---------------------------------------------------------------------
CREATE TABLE promo_codes (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code                text NOT NULL,
  description         text,
  discount_type       discount_type NOT NULL,
  discount_value      integer NOT NULL CHECK (discount_value > 0),   -- percent (1-100) or cents
  max_discount_cents  integer,
  min_order_cents     integer NOT NULL DEFAULT 0,
  job_types           job_type[] NOT NULL DEFAULT '{ride,food,package}',
  valid_from          timestamptz NOT NULL DEFAULT now(),
  valid_to            timestamptz,
  usage_limit         integer,
  per_user_limit      integer NOT NULL DEFAULT 1,
  times_used          integer NOT NULL DEFAULT 0,
  is_active           boolean NOT NULL DEFAULT true,
  created_by          uuid REFERENCES users(id),
  created_at          timestamptz NOT NULL DEFAULT now(),
  CHECK (discount_type <> 'percent' OR discount_value <= 100)
);
CREATE UNIQUE INDEX promo_codes_code_idx ON promo_codes (upper(code));

-- ---------------------------------------------------------------------
-- Jobs: the single unit of work for ride / food / package
-- ---------------------------------------------------------------------
CREATE SEQUENCE job_code_seq START 100000;

CREATE TABLE jobs (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code                 text NOT NULL UNIQUE DEFAULT ('SR' || nextval('job_code_seq')),
  type                 job_type NOT NULL,
  status               job_status NOT NULL,
  customer_id          uuid NOT NULL REFERENCES users(id),
  driver_id            uuid REFERENCES drivers(user_id),
  merchant_id          uuid REFERENCES merchants(id),
  zone_id              uuid REFERENCES service_zones(id),
  vehicle_class        vehicle_class NOT NULL,
  pickup_address       text NOT NULL,
  pickup_location      geography(Point, 4326) NOT NULL,
  dropoff_address      text NOT NULL,
  dropoff_location     geography(Point, 4326) NOT NULL,
  distance_m           integer NOT NULL CHECK (distance_m >= 0),
  duration_s           integer NOT NULL CHECK (duration_s >= 0),
  route_polyline       text,
  currency             char(3) NOT NULL DEFAULT 'USD',
  surge_multiplier     numeric(3,1) NOT NULL DEFAULT 1.0,
  fare_estimate_cents  integer NOT NULL CHECK (fare_estimate_cents >= 0),
  discount_cents       integer NOT NULL DEFAULT 0 CHECK (discount_cents >= 0),
  points_redeemed      integer NOT NULL DEFAULT 0 CHECK (points_redeemed >= 0),
  fare_final_cents     integer CHECK (fare_final_cents >= 0),
  promo_code_id        uuid REFERENCES promo_codes(id),
  payment_method       payment_method NOT NULL DEFAULT 'cash',
  payment_status       payment_status NOT NULL DEFAULT 'pending',
  notes                text,
  requested_at         timestamptz NOT NULL DEFAULT now(),
  assigned_at          timestamptz,
  picked_up_at         timestamptz,
  completed_at         timestamptz,
  cancelled_at         timestamptz,
  cancelled_by         uuid REFERENCES users(id),
  cancel_reason        text,
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CHECK ((type = 'food') = (merchant_id IS NOT NULL)),
  CHECK (status NOT IN ('assigned', 'arriving', 'arrived', 'in_progress', 'completed') OR driver_id IS NOT NULL)
);
CREATE INDEX jobs_status_idx ON jobs (status) WHERE status NOT IN ('completed', 'cancelled');
CREATE INDEX jobs_customer_idx ON jobs (customer_id, requested_at DESC);
CREATE INDEX jobs_driver_idx ON jobs (driver_id, requested_at DESC);
CREATE INDEX jobs_merchant_idx ON jobs (merchant_id, requested_at DESC) WHERE merchant_id IS NOT NULL;
CREATE INDEX jobs_requested_at_idx ON jobs (requested_at);
CREATE INDEX jobs_pickup_gix ON jobs USING gist (pickup_location) WHERE status = 'searching';
-- A driver can carry at most one active job.
CREATE UNIQUE INDEX jobs_one_active_per_driver ON jobs (driver_id)
  WHERE status IN ('assigned', 'arriving', 'arrived', 'in_progress');
CREATE TRIGGER jobs_updated_at BEFORE UPDATE ON jobs FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE food_orders (
  job_id              uuid PRIMARY KEY REFERENCES jobs(id) ON DELETE CASCADE,
  merchant_status     merchant_order_status NOT NULL DEFAULT 'placed',
  subtotal_cents      integer NOT NULL CHECK (subtotal_cents >= 0),
  delivery_fee_cents  integer NOT NULL CHECK (delivery_fee_cents >= 0),
  service_fee_cents   integer NOT NULL CHECK (service_fee_cents >= 0),
  prep_eta_min        smallint,
  accepted_at         timestamptz,
  ready_at            timestamptz,
  rejected_reason     text
);
CREATE INDEX food_orders_status_idx ON food_orders (merchant_status);

CREATE TABLE food_order_items (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id            uuid NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
  menu_item_id      uuid REFERENCES menu_items(id) ON DELETE SET NULL,
  name_snapshot     text NOT NULL,
  unit_price_cents  integer NOT NULL CHECK (unit_price_cents >= 0),
  quantity          smallint NOT NULL CHECK (quantity BETWEEN 1 AND 50),
  notes             text
);
CREATE INDEX food_order_items_job_idx ON food_order_items (job_id);

CREATE TABLE package_details (
  job_id            uuid PRIMARY KEY REFERENCES jobs(id) ON DELETE CASCADE,
  recipient_name    text NOT NULL,
  recipient_phone   text NOT NULL,
  size              package_size NOT NULL,
  weight_kg         numeric(5,2) CHECK (weight_kg > 0 AND weight_kg <= 50),
  description       text,
  delivery_pin      char(4) NOT NULL,       -- recipient reads it to the driver
  proof_photo_url   text
);

-- Immutable timeline of every status change (also feeds analytics).
CREATE TABLE job_events (
  id          bigserial PRIMARY KEY,
  job_id      uuid NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
  status      text NOT NULL,
  actor_id    uuid REFERENCES users(id),
  data        jsonb NOT NULL DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX job_events_job_idx ON job_events (job_id, created_at);

CREATE TABLE dispatch_offers (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id        uuid NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
  driver_id     uuid NOT NULL REFERENCES drivers(user_id) ON DELETE CASCADE,
  distance_m    integer NOT NULL,
  response      offer_response NOT NULL DEFAULT 'pending',
  offered_at    timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz NOT NULL,
  responded_at  timestamptz,
  UNIQUE (job_id, driver_id)
);
CREATE INDEX dispatch_offers_driver_pending_idx ON dispatch_offers (driver_id) WHERE response = 'pending';

-- High-volume GPS trail. In production, partition by month (see docs/DATABASE.md).
CREATE TABLE location_pings (
  id           bigserial PRIMARY KEY,
  driver_id    uuid NOT NULL REFERENCES drivers(user_id) ON DELETE CASCADE,
  job_id       uuid REFERENCES jobs(id) ON DELETE SET NULL,
  location     geography(Point, 4326) NOT NULL,
  speed_kmh    numeric(5,1),
  heading      smallint,
  recorded_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX location_pings_job_idx ON location_pings (job_id, recorded_at) WHERE job_id IS NOT NULL;
CREATE INDEX location_pings_driver_time_idx ON location_pings (driver_id, recorded_at DESC);

-- ---------------------------------------------------------------------
-- Ratings
-- ---------------------------------------------------------------------
CREATE TABLE ratings (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id      uuid NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
  rater_id    uuid NOT NULL REFERENCES users(id),
  target      rating_target NOT NULL,
  target_id   uuid NOT NULL,           -- users.id for driver/customer, merchants.id for merchant
  stars       smallint NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment     text,
  tags        text[] NOT NULL DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (job_id, rater_id, target)
);
CREATE INDEX ratings_target_idx ON ratings (target, target_id);

-- Keep rating aggregates on drivers / merchants current.
CREATE OR REPLACE FUNCTION apply_rating() RETURNS trigger AS $$
BEGIN
  IF NEW.target = 'driver' THEN
    UPDATE drivers
       SET rating_avg   = round(((rating_avg * rating_count) + NEW.stars) / (rating_count + 1), 2),
           rating_count = rating_count + 1
     WHERE user_id = NEW.target_id;
  ELSIF NEW.target = 'merchant' THEN
    UPDATE merchants
       SET rating_avg   = round(((rating_avg * rating_count) + NEW.stars) / (rating_count + 1), 2),
           rating_count = rating_count + 1
     WHERE id = NEW.target_id;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER ratings_apply AFTER INSERT ON ratings FOR EACH ROW EXECUTE FUNCTION apply_rating();

-- ---------------------------------------------------------------------
-- Rewards & promotions usage
-- ---------------------------------------------------------------------
CREATE TABLE reward_accounts (
  user_id          uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  points_balance   integer NOT NULL DEFAULT 0 CHECK (points_balance >= 0),
  lifetime_points  integer NOT NULL DEFAULT 0 CHECK (lifetime_points >= 0),
  tier             reward_tier NOT NULL DEFAULT 'bronze',
  updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER reward_accounts_updated_at BEFORE UPDATE ON reward_accounts FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE reward_transactions (
  id          bigserial PRIMARY KEY,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  job_id      uuid REFERENCES jobs(id) ON DELETE SET NULL,
  points      integer NOT NULL CHECK (points <> 0),
  reason      text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX reward_transactions_user_idx ON reward_transactions (user_id, created_at DESC);
CREATE UNIQUE INDEX reward_transactions_earn_once ON reward_transactions (job_id, user_id) WHERE reason = 'job_completed';

CREATE TABLE promo_redemptions (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  promo_id     uuid NOT NULL REFERENCES promo_codes(id),
  user_id      uuid NOT NULL REFERENCES users(id),
  job_id       uuid NOT NULL UNIQUE REFERENCES jobs(id) ON DELETE CASCADE,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX promo_redemptions_user_idx ON promo_redemptions (promo_id, user_id);

-- ---------------------------------------------------------------------
-- Money (payments are integrated later; these tables are ready for it)
-- ---------------------------------------------------------------------
CREATE TABLE payments (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id        uuid NOT NULL REFERENCES jobs(id),
  amount_cents  integer NOT NULL CHECK (amount_cents >= 0),
  currency      char(3) NOT NULL DEFAULT 'USD',
  method        payment_method NOT NULL,
  status        payment_status NOT NULL DEFAULT 'pending',
  provider      text,            -- e.g. 'stripe'
  provider_ref  text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX payments_job_idx ON payments (job_id);
CREATE TRIGGER payments_updated_at BEFORE UPDATE ON payments FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE driver_earnings (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id         uuid NOT NULL REFERENCES drivers(user_id),
  job_id            uuid NOT NULL UNIQUE REFERENCES jobs(id),
  gross_cents       integer NOT NULL,
  commission_cents  integer NOT NULL,
  net_cents         integer NOT NULL,
  created_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX driver_earnings_driver_idx ON driver_earnings (driver_id, created_at DESC);

-- ---------------------------------------------------------------------
-- Platform: notifications, settings, audit
-- ---------------------------------------------------------------------
CREATE TABLE notifications (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title       text NOT NULL,
  body        text NOT NULL,
  data        jsonb NOT NULL DEFAULT '{}',
  read_at     timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_unread_idx ON notifications (user_id, created_at DESC) WHERE read_at IS NULL;

CREATE TABLE platform_settings (
  key         text PRIMARY KEY,
  value       jsonb NOT NULL,
  updated_by  uuid REFERENCES users(id),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE audit_logs (
  id          bigserial PRIMARY KEY,
  actor_id    uuid REFERENCES users(id),
  action      text NOT NULL,          -- e.g. 'driver.approved'
  entity      text NOT NULL,
  entity_id   text,
  before      jsonb,
  after       jsonb,
  ip          inet,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX audit_logs_created_idx ON audit_logs (created_at DESC);
CREATE INDEX audit_logs_entity_idx ON audit_logs (entity, entity_id);

-- ---------------------------------------------------------------------
-- Analytics views
-- ---------------------------------------------------------------------
CREATE VIEW v_daily_job_stats AS
SELECT date_trunc('day', requested_at)::date               AS day,
       type,
       count(*)                                           AS jobs,
       count(*) FILTER (WHERE status = 'completed')        AS completed,
       count(*) FILTER (WHERE status = 'cancelled')        AS cancelled,
       coalesce(sum(fare_final_cents) FILTER (WHERE status = 'completed'), 0) AS gmv_cents,
       round(avg(EXTRACT(EPOCH FROM (assigned_at - requested_at))) FILTER (WHERE assigned_at IS NOT NULL))
                                                          AS avg_assign_seconds
  FROM jobs
 GROUP BY 1, 2;

COMMIT;
