# SwiftRide — Design (2026-12-05)

## Intent
A pilot-ready Uber-style platform for one city (New York first): real riders, a small driver fleet and a few restaurants.
Rides, food delivery and package delivery from one customer app, with driver, merchant, admin and super-admin surfaces.

**Success:** four loops work end to end:
1. Ride: book → nearby driver accepts → both see live GPS → complete → both can rate.
2. Food: order → restaurant accepts/prepares/ready → courier picks up and delivers with live tracking.
3. Package: pickup → drop-off, confirmed with the recipient's PIN.
4. Admin: a driver can't go online until an admin approves their documents; the dashboard shows trips, revenue and active drivers.

## Goals / non-goals / anti-goals
* Goals: one job model for all three services; role-based permissions editable by a Super Admin; responsive UI with dark/light mode; production-shaped architecture (migrations, audit log, rate limits, health checks, horizontal-scaling path).
* Non-goals (this release): card payments (record payable amounts only), file uploads (document links), push notifications, scheduled rides.
* Anti-goals: client-trusted prices; a driver able to go online without approval; two drivers assigned to one job; the Maps key shipped inside apps.

## Constraints
Flutter, Node.js, PostgreSQL, Google Maps (user's choice). Code lives in `diallme-coder/diall_ride_shop`; deployed to Render.

## Approaches considered
| Approach | Trade-off | Decision |
|---|---|---|
| **One "job" model + shared dispatch/tracking/rating** (modular monolith) | Least code; all three services work from day one; modules can split into services later | **Chosen** |
| Separate services per service type | Independent scaling and teams, but about three times the work and duplicated dispatch logic | Rejected for the pilot |
| Ride-only first, delivery later | Fastest, but drops half the request | Rejected |

## Decisions (builder's calls, stated to the user)
* Express 5 + Zod, `pg` with raw parameterised SQL (no ORM) to keep PostGIS queries explicit.
* PostGIS for zone membership, nearest-driver search and distance; Google Routes API / Places API (New) / Geocoding server-side with offline fallback.
* scrypt passwords, 15-minute JWT access tokens + rotating refresh tokens with reuse detection.
* Dispatch: top-3 ranked offers per round (proximity 60%, rating 25%, acceptance 15%), 20 s expiry, radius grows each round, 5 rounds max; advisory-locked sweeper.
* Super Admin Panel is a locked section inside the Admin web app, not a sixth app.
* Customer and Driver apps also build for web, giving a browser demo and a compile check.
* Rewards: 1 point per dollar, tier multipliers, 100 points = $1.

## Left to the builder / later
Stripe Connect, S3 or Cloudinary uploads, FCM/APNs push, Android foreground location service, background job queue at scale.
