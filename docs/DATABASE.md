# SwiftRide — Database Schema

PostgreSQL 16 + PostGIS. Source of truth: [`database/migrations/001_init.sql`](../database/migrations/001_init.sql);
reference data: [`database/seed.sql`](../database/seed.sql). Run both with `npm run migrate` in `backend/`.

## Entity relationships

```mermaid
erDiagram
  roles ||--o{ role_permissions : grants
  roles ||--o{ users : "has role"
  users ||--o| drivers : "is a"
  users ||--o{ merchants : owns
  users ||--o{ refresh_tokens : sessions
  users ||--o{ saved_places : saves
  users ||--o| reward_accounts : earns
  drivers ||--o{ vehicles : drives
  drivers ||--o{ driver_documents : uploads
  merchants ||--o{ merchant_members : staff
  merchants ||--o{ menu_categories : has
  merchants ||--o{ menu_items : sells
  service_zones ||--o{ pricing_rules : prices
  service_zones ||--o{ jobs : "served in"
  users ||--o{ jobs : "books (customer)"
  drivers ||--o{ jobs : fulfils
  merchants ||--o{ jobs : "prepares (food)"
  jobs ||--o| food_orders : "food details"
  jobs ||--o{ food_order_items : contains
  jobs ||--o| package_details : "package details"
  jobs ||--o{ job_events : timeline
  jobs ||--o{ dispatch_offers : offered
  jobs ||--o{ location_pings : "GPS trail"
  jobs ||--o{ ratings : rated
  jobs ||--o| driver_earnings : pays
  jobs ||--o{ payments : charges
  promo_codes ||--o{ promo_redemptions : used
  reward_accounts ||--o{ reward_transactions : ledger
```

## Tables

### Identity & access
| Table | Purpose | Key columns |
|---|---|---|
| `roles` | Built-in and custom roles | `key` (PK, e.g. `admin`), `is_system` |
| `permissions` | Permission catalogue | `key` (e.g. `drivers.verify`), `description` |
| `role_permissions` | Grants (supports `*` and `prefix.*`) | `role_key`, `permission_key` |
| `users` | Every person (customer, driver, merchant, staff) | `role_key`, `email` (case-insensitive unique), `phone`, `password_hash` (scrypt), `theme_pref`, `status` |
| `refresh_tokens` | Rotating sessions | `token_hash` (SHA-256), `expires_at`, `revoked_at` |
| `saved_places` | "Home", "Work" | `location geography(Point)` |

### Geography & pricing
| Table | Purpose | Key columns |
|---|---|---|
| `service_zones` | Where SwiftRide operates | `area geography(MultiPolygon)` (GiST), `currency`, `timezone`, `is_active` |
| `pricing_rules` | Fare formula per zone × service × vehicle | `base_fare_cents`, `per_km_cents`, `per_minute_cents`, `minimum_fare_cents`, `booking_fee_cents`, `surge_cap` |
| `platform_settings` | Commission, service fee, dispatch, rewards | `key`, `value jsonb` |

### Drivers
| Table | Purpose | Key columns |
|---|---|---|
| `drivers` | Driver profile + live state | `verification_status`, `is_online`, `current_location` (GiST, partial on `is_online`), `rating_avg`, `offers_received/accepted`; CHECK: only approved drivers can be online |
| `vehicles` | One active vehicle per driver | `vehicle_class` (`bike` `economy` `comfort` `xl` `van`), unique plate |
| `driver_documents` | Verification documents | `doc_type`, `file_url`, `expires_at`, `status`, `reviewed_by` |

### Merchants
| Table | Purpose | Key columns |
|---|---|---|
| `merchants` | Restaurants / stores | `status` (needs approval), `is_open`, `location` (GiST), `cuisines text[]` (GIN), `commission_rate`, `prep_time_min` |
| `merchant_members` | Owner / manager / staff logins | `member_role` |
| `menu_categories`, `menu_items` | Menu | `price_cents`, `is_available`, `sort_order` |

### Jobs (rides, food, packages)
| Table | Purpose | Key columns |
|---|---|---|
| `jobs` | The unit of work | `type`, `status`, `customer_id`, `driver_id`, `merchant_id` (food only — CHECK), pickup/dropoff `geography(Point)`, `distance_m`, `duration_s`, `route_polyline`, `fare_estimate_cents`, `discount_cents`, `points_redeemed`, `fare_final_cents`, `payment_method`, `payment_status` |
| `food_orders` | Kitchen state + basket totals | `merchant_status` (`placed → accepted → preparing → ready → picked_up`), `subtotal/delivery/service_fee_cents` |
| `food_order_items` | Basket lines (name and price **snapshotted**) | `name_snapshot`, `unit_price_cents`, `quantity` |
| `package_details` | Recipient + proof | `recipient_name/phone`, `size`, `weight_kg`, `delivery_pin` |
| `job_events` | Immutable timeline | `status`, `actor_id`, `data jsonb` |
| `dispatch_offers` | Offers sent to drivers | `response` (`pending/accepted/declined/expired`), `expires_at`; unique (job, driver) |
| `location_pings` | GPS trail while on a job | `location`, `speed_kmh`, `heading` |

### Ratings, rewards, money, platform
| Table | Purpose |
|---|---|
| `ratings` | 1–5 stars + tags + comment; a trigger keeps `drivers.rating_avg` / `merchants.rating_avg` current |
| `reward_accounts`, `reward_transactions` | Points balance, lifetime points, tier; ledger (earn once per job enforced by a unique index) |
| `promo_codes`, `promo_redemptions` | Percent or fixed discounts with limits, dates, services |
| `payments` | One `pending` row per completed job, ready for a payment provider |
| `driver_earnings` | Gross, commission, net per job |
| `notifications` | In-app inbox (approvals, document feedback) |
| `audit_logs` | Who changed what, before/after, IP |

### Views
* `v_daily_job_stats` — jobs, completed, cancelled, gross bookings and average seconds-to-assign per day and service. Powers the admin dashboard.

## Integrity rules enforced in the database
* A food job must have a merchant; rides and packages must not (`CHECK`).
* Assigned / in-progress / completed jobs must have a driver (`CHECK`).
* **A driver can hold only one active job** — partial unique index `jobs_one_active_per_driver`.
* Only approved drivers can be online (`CHECK`).
* Money is integer cents everywhere; percentages and ratings are bounded by `CHECK`s.
* Rating aggregates are updated in the same transaction as the rating (trigger).

## Indexes worth knowing
| Index | Serves |
|---|---|
| `drivers_online_location_gix` (GiST, partial) | Nearest online drivers (`ST_DWithin`, `<->`) |
| `merchants_location_gix` (GiST) | Restaurants near the customer |
| `service_zones_area_gix` (GiST) | "Is this point inside a zone?" |
| `jobs_status_idx` (partial, open jobs only) | Dispatch, live map, surge |
| `jobs_customer_idx`, `jobs_driver_idx`, `jobs_merchant_idx` | Activity lists |
| `dispatch_offers_driver_pending_idx` | A driver's pending offers |

## Growth notes
* Partition `location_pings` and `job_events` by month once they pass ~50M rows (`PARTITION BY RANGE (recorded_at)`), and drop pings older than your retention period (for example 90 days).
* Move analytics queries to a read replica, or materialise `v_daily_job_stats` nightly.
