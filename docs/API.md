# SwiftRide — API Reference (v1)

Base URL: `https://<api-host>/api/v1` · JSON in and out · money in **integer cents** · coordinates in decimal degrees.

**Auth:** `Authorization: Bearer <accessToken>` on everything except `/auth/*` and `/health`.
Access tokens last 15 minutes. Call `POST /auth/refresh` to rotate. The Flutter client does this automatically.

**Errors:** `{"error": {"message": "Readable text", "details": {...}}}`. The codes used are
`400` invalid input, `401` sign in, `403` not allowed, `404` not found, `409` conflict (state changed), `422` business rule, `429` rate limit, `503` maps not configured.

**Permissions** are shown in brackets. Super Admin holds `*`.

## Health
| Method | Path | Notes |
|---|---|---|
| GET | `/health` | `{status, db}` — used by Render health checks |

## Auth
| Method | Path | Body | Returns |
|---|---|---|---|
| POST | `/auth/register` | `fullName, email?, phone?, password (8+), role: customer\|driver\|merchant` | `{accessToken, refreshToken, user, permissions}` |
| POST | `/auth/login` | `identifier (email or phone), password` | same |
| POST | `/auth/refresh` | `refreshToken` | new pair (old one revoked; reuse revokes all sessions) |
| POST | `/auth/logout` | `refreshToken` | 204 |

## Me
| Method | Path | Notes |
|---|---|---|
| GET | `/me` | user, permissions, driver/merchant/rewards summary |
| PATCH | `/me` | `fullName?, avatarUrl?, themePref? (system\|light\|dark)` |
| POST | `/me/password` | `{currentPassword, newPassword}` → new token pair; other sessions are signed out (staff need 12+ characters) |
| GET / POST / DELETE | `/me/places`, `/me/places/:id` | saved places `{label, address, lat, lng}` |
| GET | `/me/notifications` · POST `/me/notifications/:id/read` | in-app inbox |

## Maps (server-side Google)
| Method | Path | Notes |
|---|---|---|
| GET | `/maps/autocomplete?q=&lat=&lng=` | Places API (New) suggestions `{placeId, description, mainText, secondaryText}` |
| GET | `/maps/place/:placeId` | `{address, lat, lng}` |
| GET | `/maps/reverse?lat=&lng=` | street address for a pin or GPS fix |

## Catalog (food)
| Method | Path | Notes |
|---|---|---|
| GET | `/merchants?lat=&lng=&q=&cuisine=&radiusM=` | approved stores nearby, open first |
| GET | `/merchants/:id` | store + menu grouped by category |

## Customer — jobs [`jobs.create`]
| Method | Path | Body / notes |
|---|---|---|
| POST | `/quotes` | **ride/package:** `{type, pickup{lat,lng,address}, dropoff, vehicleClass?}` · **food:** `{type:"food", dropoff, food{merchantId, items[{menuItemId, quantity, notes?}]}}` → route + one option per vehicle class with a full breakdown |
| POST | `/jobs` | quote body + `vehicleClass` (ride/package), `package{recipientName, recipientPhone, size, weightKg?, description?}`, `paymentMethod` (cash for now), `promoCode?`, `usePoints?`, `notes?` → **201** job (prices recomputed server-side) |
| GET | `/jobs?scope=active\|past\|all&type=` | my jobs |
| GET | `/jobs/:id` | job (view depends on the caller: customer, driver, merchant or staff) |
| GET | `/jobs/:id/events` | timeline |
| GET | `/jobs/:id/track` | `{status, driver{lat,lng,heading,at}, etaSeconds, heading: pickup\|dropoff}` |
| POST | `/jobs/:id/cancel` | `{reason?}` — allowed until pickup |
| POST | `/jobs/:id/ratings` [`ratings.create`] | `{target: driver\|customer\|merchant, stars 1–5, comment?, tags[]}` |
| GET | `/rewards` [`rewards.use`] | points, tier, next tier, history |
| POST | `/promos/validate` | `{code, type, subtotalCents}` → `{ok, discountCents \| reason}` |

**Job object (abridged)**
```json
{
  "id": "…", "code": "SR100042", "type": "ride", "status": "arriving",
  "nextStatuses": ["arrived", "searching"],
  "vehicleClass": "economy",
  "pickup": {"address": "…", "lat": 40.758, "lng": -73.985},
  "dropoff": {"address": "…", "lat": 40.706, "lng": -73.996},
  "route": {"distanceM": 7400, "durationS": 1210, "polyline": "…"},
  "fare": {"currency": "USD", "estimateCents": 2300, "discountCents": 0, "finalCents": null, "surgeMultiplier": 1},
  "payment": {"method": "cash", "status": "pending"},
  "driver": {"id": "…", "name": "Ana", "rating": 4.9, "location": {"lat": 40.75, "lng": -73.99, "heading": 180},
             "vehicle": {"make": "Toyota", "model": "Camry", "color": "Black", "plate": "ABC123"}},
  "merchant": null, "food": null, "package": null
}
```

## Driver [`jobs.fulfil`]
| Method | Path | Notes |
|---|---|---|
| GET | `/driver/profile` | status, vehicle, latest document per type, missing documents, today's earnings |
| PUT | `/driver/vehicle` | `{vehicleClass, make, model, year?, color?, plateNumber}` — sends an approved driver back to review |
| POST | `/driver/documents` | `{docType, fileUrl, expiresAt?}` |
| PATCH | `/driver/availability` | `{online, lat?, lng?}` — online requires approval + vehicle + location |
| POST | `/driver/location` | `{lat, lng, heading?, speedKmh?}` (HTTP fallback for the socket) |
| GET | `/driver/offers` | pending offers |
| POST | `/driver/offers/:id/accept` · `/decline` | first to accept wins (409 otherwise) |
| GET | `/driver/jobs/active` · `/driver/jobs` | current job · history |
| POST | `/driver/jobs/:id/status` | `{status: arriving\|arrived\|in_progress\|completed\|searching(release)\|cancelled(no-show), deliveryPin?, reason?}` |
| GET | `/driver/earnings?days=7` | totals + daily series |

## Merchant [`merchant.operate`]
| Method | Path | Notes |
|---|---|---|
| POST / GET / PATCH | `/merchant/store` | create (pending approval), read, update (`isOpen` only once approved) |
| GET | `/merchant/menu` | categories + items |
| POST / PATCH / DELETE | `/merchant/menu/categories[/:id]` | |
| POST / PATCH / DELETE | `/merchant/menu/items[/:id]` | `{categoryId?, name, description?, priceCents, imageUrl?, isAvailable, sortOrder}` |
| GET | `/merchant/orders?scope=active\|past` | |
| POST | `/merchant/orders/:id/accept` | `{prepEtaMin?}` → starts courier dispatch |
| POST | `/merchant/orders/:id/reject` | `{reason}` → cancels the order |
| POST | `/merchant/orders/:id/preparing` · `/ready` | kitchen progress (courier can pick up once ready) |
| GET | `/merchant/insights?days=30` | sales, payout, orders, prep time, rating, daily series, top items |

## Admin
| Method | Path | Permission |
|---|---|---|
| GET | `/admin/overview` | `analytics.read` |
| GET | `/admin/analytics?days=30` | `analytics.read` — daily series, by service, top merchants, cancel reasons, hourly demand |
| GET | `/admin/live` | `jobs.read_all` — online drivers + active jobs (then the `ops` socket room) |
| GET | `/admin/users?role=&status=&q=` | `users.read` |
| PATCH | `/admin/users/:id/status` | `users.manage` — `{status: active\|suspended, reason?}` (revokes sessions) |
| GET | `/admin/drivers?status=` · `/admin/drivers/:id` | `drivers.read` |
| PATCH | `/admin/documents/:id` | `drivers.verify` — `{status: approved\|rejected, notes?}` |
| POST | `/admin/drivers/:id/decision` | `drivers.verify` — `{decision: approve\|reject\|suspend\|reinstate, reason?}` (approve needs every required document approved) |
| GET | `/admin/merchants?status=&q=` | `merchants.read` |
| POST | `/admin/merchants/:id/decision` | `merchants.manage` — `{decision, reason?, commissionRate?}` |
| GET | `/admin/jobs?status=&type=&q=` · `/admin/jobs/:id` | `jobs.read_all` |
| POST | `/admin/jobs/:id/cancel` | `jobs.manage` |
| GET / POST / PATCH | `/admin/promos[/:id]` | `promos.manage` |
| GET / POST / PATCH | `/admin/pricing[/:id]` | `pricing.manage` |
| GET | `/admin/audit-logs?entity=` | `audit.read` |

## Super Admin
| Method | Path | Permission |
|---|---|---|
| GET | `/super/permissions` | `roles.manage` |
| GET / POST | `/super/roles` | `roles.manage` — create custom roles |
| PUT | `/super/roles/:key/permissions` | `roles.manage` — `{permissions: [...]}` (Super Admin is locked) |
| DELETE | `/super/roles/:key` | `roles.manage` — custom roles with no users |
| GET / POST / PATCH | `/super/staff[/:id]` | `staff.manage` — create admins, managers, custom-role staff |
| GET / POST / PATCH | `/super/zones[/:id]` | `zones.manage` — `{name, city, currency, timezone, polygon: [[lng,lat], …]}` |
| GET / PUT | `/super/settings[/:key]` | `settings.manage` — `commission`, `service_fee`, `dispatch`, `rewards`, `support` |

## Real-time (Socket.IO)
Connect to the API origin with `{ auth: { token: <accessToken> } }`, websocket transport.

| Direction | Event | Payload |
|---|---|---|
| client → server | `job:subscribe` (ack) | `{jobId}` → `{ok, job}`; join the job's live location room |
| client → server | `job:unsubscribe` | `{jobId}` |
| client → server | `driver:location` (ack) | `{lat, lng, heading?, speedKmh?}` — drivers only |
| client → server | `ops:subscribe` (ack) | staff with `jobs.read_all` |
| server → client | `job:updated` | job (per-viewer view) — to customer, driver, ops |
| server → client | `merchant:order` | job — to the store's room |
| server → client | `job:offer` | `{offerId, jobId, type, pickupAddress, dropoffAddress, distanceToPickupM, tripDistanceM, tripDurationS, estimatedEarningsCents, expiresAt}` |
| server → client | `job:offer_closed` | `{offerId, jobId, reason: taken\|expired}` |
| server → client | `job:released` | `{jobId}` — to the driver who released it |
| server → client | `driver:location` | `{driverId, jobId?, lat, lng, heading, speedKmh, at, busy?}` |
| server → client | `account:updated` | `{verificationStatus}` — after an admin decision |

## Roles and default permissions
| Permission | Super Admin | Admin | Manager | Merchant | Driver | Customer |
|---|:-:|:-:|:-:|:-:|:-:|:-:|
| users.read / users.manage | ✓ | ✓ / ✓ | ✓ / – | | | |
| drivers.read / drivers.verify | ✓ | ✓ / ✓ | ✓ / ✓ | | | |
| merchants.read / merchants.manage | ✓ | ✓ / ✓ | ✓ / – | | | |
| jobs.read_all / jobs.manage | ✓ | ✓ / ✓ | ✓ / – | | | |
| analytics.read | ✓ | ✓ | ✓ | | | |
| promos.manage, pricing.manage, audit.read | ✓ | ✓ | | | | |
| zones.manage, roles.manage, staff.manage, settings.manage | ✓ | | | | | |
| jobs.create | ✓ | | | | | ✓ |
| jobs.fulfil | ✓ | | | | ✓ | |
| merchant.operate | ✓ | | | ✓ | | |
| ratings.create | ✓ | | | ✓ | ✓ | ✓ |
| rewards.use | ✓ | | | | ✓ | ✓ |

The Super Admin can change every grant except their own in **Admin → Super Admin → Roles & permissions**.
