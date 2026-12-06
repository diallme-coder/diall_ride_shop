# SwiftRide 🚗🍔📦

**Rides, food delivery and package delivery on one platform.** Built with Flutter, Node.js, PostgreSQL + PostGIS and Google Maps.

**SwiftRide operates in Guinea only.** Two service zones: *Grand Conakry* (the peninsula and metro area) and *Guinée*
(the national border, for trips between towns). Prices are in Guinean francs (GNF, no decimals): a short economy ride in
Conakry starts at about 20 000 GNF and a Moto (moto-taxi) ride at about 5 000 GNF. Address search only returns places in
Guinea, and the apps open on Kaloum. Zones and prices can be changed in the Admin console (Pricing) and Super Admin (Service zones).

| App | For | Platforms | Folder |
|---|---|---|---|
| **Customer app** | Book rides, order food, send packages, track live, rate, earn rewards | iOS · Android · Web | `flutter/apps/customer_app` |
| **Driver app** | Verification, go online, offers with countdown, step-by-step jobs, earnings | iOS · Android · Web | `flutter/apps/driver_app` |
| **Merchant Portal** | Live order board, menu, insights, store settings | Web (responsive) | `flutter/apps/merchant_portal` |
| **Admin Dashboard + Super Admin Panel** | Analytics, live map, verification, users, promos, pricing, audit log; roles & permissions, staff, zones, settings | Web (responsive) | `flutter/apps/admin_console` |
| **API** | REST + Socket.IO, dispatch, pricing, RBAC | Node.js 20+ | `backend` |
| **Database** | Schema, seed data | PostgreSQL 16 + PostGIS | `database` |

All four apps share `flutter/packages/swiftride_core`: theme with **dark/light mode**, API client with automatic token refresh,
session and permissions, the Socket.IO client, Google Maps widget, address search and responsive layout.

## Documentation
* [Architecture](docs/ARCHITECTURE.md) — system design, dispatch, pricing, security, scaling path
* [Database schema](docs/DATABASE.md) — ER diagram, every table, integrity rules, indexes
* [API reference](docs/API.md) — every endpoint, socket events, role permissions matrix
* [User flows](docs/USER_FLOWS.md) — customer, driver, merchant, admin journeys
* [Wireframes](docs/WIREFRAMES.md) — every key screen, phone and desktop

## Quick start (local)

**Requirements:** Docker, Node.js 20+, Flutter 3.24+.

```bash
# 1. Database (PostgreSQL 16 + PostGIS) and API
cp backend/.env.example backend/.env      # set JWT_SECRET, SUPERADMIN_EMAIL/PASSWORD, optional GOOGLE_MAPS_API_KEY
docker compose up -d db
cd backend && npm install && npm run release && npm run dev   # migrate + seed + first accounts, then API on :4000
npm test                                                      # unit tests (pricing, state machine, RBAC, rewards, dispatch, promos)

# 2. Any web app
cd flutter/apps/admin_console
flutter create --platforms=web .          # once — adds icons/manifest, keeps our index.html
flutter run -d chrome --dart-define=API_URL=http://localhost:4000 --dart-define=MAPS_ENABLED=false

# 3. Mobile apps (Customer / Driver)
GOOGLE_MAPS_ANDROID_KEY=… GOOGLE_MAPS_IOS_KEY=… bash flutter/tool/setup_mobile.sh customer_app
cd flutter/apps/customer_app && flutter run --dart-define=API_URL=http://10.0.2.2:4000   # Android emulator → host
```

`SEED_DEMO=true` + `DEMO_PASSWORD=…` creates demo accounts that all use that password:
`customer@demo.swiftride.app`, `driver@demo.swiftride.app` (approved, in Kaloum) and
`merchant@demo.swiftride.app` (Chez Fatou, Kaloum, open, with a Guinean menu), plus the promo code `WELCOME20` (20%, up to 20 000 GNF).

## Google Maps setup
Enable these on your Google Cloud project:

| Key | Used by | APIs |
|---|---|---|
| Server key → `GOOGLE_MAPS_API_KEY` (API) | routes, address search, reverse geocoding | **Routes API, Places API (New), Geocoding API** |
| Browser key → `GOOGLE_MAPS_WEB_KEY` (web build) | web maps | Maps JavaScript API (restrict to your web domains) |

Restrict the server key to those three APIs, and the browser key to `https://swiftride-*.onrender.com/*`. One key can serve both while testing, but it is then visible in the web apps' source, so give it API restrictions at least.
| Android / iOS keys (`setup_mobile.sh`) | phone maps | Maps SDK for Android / iOS |

**Without keys everything still works, for free, on OpenStreetMap:** map tiles from openstreetmap.org,
address search and reverse geocoding from Photon (photon.komoot.io), and driving routes from OSRM
(router.project-osrm.org). Google takes over automatically once the keys are set. The public OSM servers are fine for
a pilot; for heavy traffic, self-host Photon/OSRM (`PHOTON_URL`, `OSRM_URL`) or switch to Google.

## Deploy (Render)
`render.yaml` describes the full stack: Postgres, API, and the four web apps. Render generates `JWT_SECRET`, `SUPERADMIN_PASSWORD` (login `admin@swiftride.app`) and `DEMO_PASSWORD`; read them on the API service's Environment tab, then change the admin password in the app (key icon). Add `GOOGLE_MAPS_API_KEY` (API) and `GOOGLE_MAPS_WEB_KEY` (web apps) in the dashboard when ready.
The API runs migrations and creates the first Super Admin on every start (both are idempotent).
Web apps build with `flutter/tool/build_web.sh`, which installs Flutter on the build machine.

## Live deployment (Render)
| App | URL | Sign in as |
|---|---|---|
| Customer (web) | https://swiftride-customer.onrender.com | `customer@demo.swiftride.app` |
| Driver (web) | https://swiftride-driver.onrender.com | `driver@demo.swiftride.app` (approved, parked in Kaloum) |
| Merchant Portal | https://swiftride-merchant.onrender.com | `merchant@demo.swiftride.app` (Chez Fatou) |
| Admin Dashboard + Super Admin | https://swiftride-admin-88cw.onrender.com | `admin@swiftride.app` (Super Admin) · `ops@swiftride.app` (Admin) · `manager@swiftride.app` (Manager) |
| API | https://swiftride-api-rghi.onrender.com/health | — |

Passwords are set through the API service's environment on Render (`SUPERADMIN_PASSWORD`, `ADMIN_PASSWORD`, `MANAGER_PASSWORD`,
`DEMO_CUSTOMER_PASSWORD`, `DEMO_DRIVER_PASSWORD`, `DEMO_MERCHANT_PASSWORD`). Changing one there resets that account on the next deploy;
changing it in the app (key icon / Change password) is kept.

## Status
Built: everything in the table above, end to end. Payments are deliberately deferred — completed jobs record a
`pending` payment so a provider (for example Stripe Connect) can be added without changing the flows.
Next steps are listed in [Architecture → What's next](docs/ARCHITECTURE.md#9-whats-next-not-in-this-release).
