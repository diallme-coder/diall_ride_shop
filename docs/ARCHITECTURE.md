# SwiftRide — System Architecture

SwiftRide is one platform for **rides, food delivery and package delivery**. The core idea is that every
request is a **job**: a ride, a food order and a package are the same object with type-specific details.
They share one dispatch engine, one live-tracking channel, one rating system and one analytics pipeline.

## 1. System overview

```mermaid
flowchart LR
  subgraph Clients["Flutter clients (one shared package: swiftride_core)"]
    C[Customer app<br/>iOS · Android · Web]
    D[Driver app<br/>iOS · Android · Web]
    M[Merchant Portal<br/>Web]
    A[Admin Dashboard<br/>+ Super Admin Panel<br/>Web]
  end

  subgraph Edge
    LB[HTTPS load balancer<br/>Render / Cloud LB]
  end

  subgraph API["Node.js API (stateless, N instances)"]
    REST[Express REST<br/>/api/v1]
    WS[Socket.IO<br/>live events]
    DISP[Dispatch sweeper<br/>advisory-locked]
  end

  subgraph Data
    PG[(PostgreSQL 16<br/>+ PostGIS)]
    R[(Redis<br/>Socket.IO adapter)]
  end

  G[[Google Maps Platform<br/>Routes · Places New · Geocoding]]

  C & D & M & A -->|JWT over HTTPS| LB --> REST
  C & D & M & A -->|WebSocket| LB --> WS
  REST --> PG
  WS --> PG
  DISP --> PG
  WS <-->|pub/sub when >1 instance| R
  REST -->|server-side key| G
```

| Layer | Technology | Why |
|---|---|---|
| Apps | Flutter 3.24+, Material 3 | One codebase for iOS, Android and web; shared theme with dark/light mode |
| Shared client code | `flutter/packages/swiftride_core` | API client with token refresh, session and permissions, Socket.IO client, maps, address picker, widgets |
| API | Node.js 20+, Express 5, Zod | Small, fast and easy to hire for; async errors handled natively in Express 5 |
| Real time | Socket.IO 4 (+ Redis adapter) | Rooms per user, job, merchant and ops; reconnection; works through proxies |
| Database | PostgreSQL 16 + PostGIS 3 | Transactions for money and state; `ST_DWithin` and KNN `<->` for nearest drivers |
| Maps | Google Routes API, Places API (New), Geocoding API | Called **server-side** so the key never ships in an app; offline estimate fallback |
| Hosting | Render (API, Postgres, static web apps) | Simple path to production; Docker image included for any other cloud |

## 2. Backend modules

```
backend/src
├── app.js / server.js        HTTP + Socket.IO bootstrap, graceful shutdown
├── config.js / db.js         env config, pg pool, tx() helper, geography SQL helpers
├── domain/                   PURE business rules (unit tested, no I/O)
│   ├── pricing.js            fares, surge, food totals, driver payout
│   ├── jobStateMachine.js    allowed status transitions per actor
│   ├── dispatch.js           driver ranking, radius growth, vehicle eligibility, required documents
│   ├── rewards.js            points, tiers, redemption
│   ├── promo.js              promo code rules
│   └── geo.js                haversine + offline route estimate
├── rbac/                     permission catalogue + cached role grants
├── services/                 I/O orchestration
│   ├── jobService.js         create job (quote → promo → points → insert), transition(), settlement
│   ├── dispatchService.js    offer rounds, accept (race-safe), decline, sweeper
│   ├── pricingService.js     zones, rules, live surge, quotes
│   ├── locationService.js    GPS fixes → DB + live stream
│   ├── maps.js               Google Routes / Places / Geocoding
│   └── settings.js           platform settings with defaults
├── realtime/                 Socket.IO server + emit helpers
└── routes/                   auth, me, catalog, jobs, driver, merchant, admin, superAdmin, maps
```

**Rule of thumb:** routes validate input (Zod) and check permissions; services own transactions; the
`domain/` folder holds every rule worth testing and never touches the network or the database.

## 3. The job lifecycle (state machine)

```mermaid
stateDiagram-v2
  [*] --> pending_merchant: food order placed
  [*] --> searching: ride / package requested
  pending_merchant --> searching: merchant accepts
  pending_merchant --> cancelled: merchant rejects / customer cancels
  searching --> assigned: driver accepts offer
  searching --> cancelled: customer cancels / no drivers after 5 rounds
  assigned --> arriving: driver starts heading over
  assigned --> searching: driver releases
  arriving --> arrived
  arriving --> searching: driver releases
  arrived --> in_progress: picked up (food: only when kitchen marks READY)
  arrived --> cancelled: customer no-show
  in_progress --> completed: package needs the recipient's 4-digit PIN
  in_progress --> cancelled: admin only
  completed --> [*]
  cancelled --> [*]
```

Every transition goes through `transition()`, which:
1. locks the job row (`SELECT … FOR UPDATE`),
2. checks the actor owns the job and that the state machine allows the move,
3. applies timestamps and side effects (earnings, a pending payment row and reward points on completion; giving back points and promo use on cancellation),
4. appends an immutable `job_events` row,
5. publishes the right view to each party over Socket.IO. A customer sees the delivery PIN; a merchant never sees the customer's phone.

## 4. Dispatch

```mermaid
sequenceDiagram
  participant API
  participant DB as PostgreSQL/PostGIS
  participant D1 as Driver A
  participant D2 as Driver B
  API->>DB: approved, online, idle drivers within radius with an eligible vehicle (ST_DWithin, ORDER BY <->)
  API->>API: rank — 60% proximity, 25% rating, 15% acceptance rate
  API->>DB: insert offers for the top 3 (expire in 20 s)
  API-->>D1: job:offer (earnings, pickup, countdown)
  API-->>D2: job:offer
  D1->>API: accept
  API->>DB: lock job → assign → expire other offers
  API-->>D2: job:offer_closed
  Note over API: no taker → sweeper starts round 2 with a 1.5× radius … up to 5 rounds, then cancels with "no drivers"
```

* **Race safety:** acceptance locks the job row, so two drivers can't both win. A partial unique index
  (`jobs_one_active_per_driver`) also stops one driver holding two active jobs.
* **Multi-instance safety:** the sweeper takes a Postgres advisory lock, so only one API instance runs it at a time.
* **Food:** dispatch starts when the restaurant accepts. The courier can't mark pickup until the kitchen marks the order *ready*.

## 5. Pricing

`fare = max(round((base + km × per_km + min × per_min) × surge), minimum) + booking_fee`

* Rules are kept per **zone × service × vehicle class** and edited in Admin → Pricing.
* Surge = 1 + 0.5 × (open requests ÷ idle drivers − 1), rounded to 0.1 and capped per rule.
* Food = item subtotal (always priced from the DB, never from the client) + delivery fee (the formula above) + service fee (% of subtotal, with a floor).
* The driver payout is the fare minus commission. For food it's the delivery fee minus the delivery commission. The restaurant payout is the subtotal minus its own commission.
* **Payments are deferred:** each completed job writes a `payments` row with status `pending`. Adding Stripe means
  adding a provider that turns those into charges. No change to the job flow is needed.

## 6. Live GPS tracking

* The driver app streams a fix every **10 m** of movement over the socket (`driver:location`). It falls back to `POST /driver/location` at most every 5 s when the socket is down.
* The API updates `drivers.current_location` (GiST-indexed) and, during a job, appends to `location_pings`. It then emits to `job:<id>`, which the customer is following, and to `ops`, which feeds the admin live map.
* Customers subscribe with `job:subscribe`. As a safety net, the app also polls `GET /jobs/:id` every 15 s.

## 7. Security

| Concern | Approach |
|---|---|
| Authentication | Short-lived JWT access tokens (15 min) + rotating refresh tokens stored as SHA-256 hashes; reuse of a rotated token revokes all of that user's sessions |
| Passwords | scrypt (N=16384) from Node's standard library; staff passwords need 12+ characters |
| Authorisation | Role → permission grants in the DB (`role_permissions`), editable by the Super Admin, checked on every route and socket action; wildcards (`drivers.*`, `*`) |
| Data scoping | Every customer, driver and merchant query is filtered by the caller's ID; jobs return a per-viewer view (PIN, phone numbers) |
| Input | Zod schemas on every body, query and path parameter; parameterised SQL only |
| Abuse | Rate limits on auth (50 / 15 min) and address search (120 / min per user); Helmet headers; CORS allow-list |
| Audit | `audit_logs` records every admin decision (driver/merchant approvals, suspensions, pricing, roles, settings) with before/after |
| Secrets | Env vars only; the first Super Admin is created from `SUPERADMIN_EMAIL` / `SUPERADMIN_PASSWORD`, never seeded in code |

## 8. Scaling path

| Stage | Load | Change |
|---|---|---|
| Pilot (now) | 1 city, < 50 rps | 1 API instance, managed Postgres, no Redis |
| Growth | 10k daily jobs | 2–4 API instances + **Redis adapter** (`REDIS_URL`) for Socket.IO; Postgres read replica for analytics |
| Scale | 100k+ daily jobs | Partition `location_pings` and `job_events` by month; move the sweeper to a queue (BullMQ / Cloud Tasks); keep driver positions in Redis GEO and write Postgres every 30 s; materialise `v_daily_job_stats` |
| Multi-city | many zones | Zone-sharded dispatch workers; per-zone pricing and settings are already in the schema |

The modules map cleanly to future services if a team wants to split them: `dispatch`, `jobs`,
`catalog/merchant`, `identity/rbac`, `analytics`. The `domain/` layer moves with no changes.

## 9. What's next (not in this release)

* **Payments** (Stripe Connect: card capture at completion, payouts to drivers and merchants).
* **File storage** for driver documents and menu photos (S3 or Cloudinary with signed uploads). Drivers currently submit document links.
* **Push notifications** (FCM / APNs) for offers when the app is in the background, and SMS for package recipients.
* **Background location** for the driver app (Android foreground service). The setup script already adds the permissions.
* Scheduled rides, multi-stop trips and in-app chat.
