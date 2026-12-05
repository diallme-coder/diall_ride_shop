# SwiftRide Implementation Plan

> Executed natively in one session (the user asked for the code to be pushed and deployed).

**Goal:** Ship the SwiftRide pilot: schema, API, four Flutter apps, docs, Render deployment.
**Architecture:** Modular Node.js monolith over PostgreSQL/PostGIS; one job model; Socket.IO for live events; shared Flutter package.
**Tech stack:** Node 20+, Express 5, Zod, pg, Socket.IO 4; PostgreSQL 16 + PostGIS; Flutter 3.24+; Google Maps Platform.
**Spec:** `docs/superpowers/specs/2026-12-05-swiftride-design.md`

## Global constraints
* Money is integer cents end to end; prices are always recomputed server-side.
* Every state change goes through `transition()` and writes `job_events`.
* Every admin decision writes `audit_logs`.
* No secrets in the repo; the first Super Admin comes from env.

## Review focus (inputs most likely to bite)
1. Two drivers accepting the same offer at once → exactly one wins (row lock + partial unique index).
2. Customer cancels while the merchant accepts → no dispatch for a cancelled order (`transition` validates; kitchen status is rolled back).
3. Food courier tries to pick up before the kitchen is ready → 409.
4. Wrong package PIN → 422 and the job stays in progress.
5. Expired access token on a long-lived socket → client reconnects with a refreshed token.

## Tasks
- [x] **1. Schema + seed** — `database/migrations/001_init.sql`, `database/seed.sql`; validated on PostgreSQL 16; seed re-runnable.
- [x] **2. Domain rules + tests** — `backend/src/domain/*`, `backend/tests/*` (`npm test`).
- [x] **3. API** — auth, me, maps, catalog, jobs, driver, merchant, admin, super admin, Socket.IO, dispatch sweeper, migrate/bootstrap scripts.
- [x] **4. Flutter core** — theme, API client, session, realtime, maps, place picker, widgets.
- [x] **5. Apps** — customer, driver, merchant portal, admin console (+ Super Admin).
- [x] **6. Docs** — architecture, database, API, user flows, wireframes.
- [x] **7. Delivery** — push to GitHub; deploy to Render (Postgres, API, 4 static web apps); smoke-test.
