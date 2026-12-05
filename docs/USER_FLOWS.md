# SwiftRide — User Flows

Each flow names the screens involved (see [WIREFRAMES.md](WIREFRAMES.md)) and the API calls behind them (see [API.md](API.md)).

## 1. Customer books a ride

```mermaid
flowchart TD
  A[Home] -->|Ride| B[Book a ride<br/>pickup = current location]
  B --> C{Where to?}
  C -->|search / saved place / pin| D[Quote: SwiftRide · Comfort · XL<br/>price, ETA, busy pricing badge]
  D --> E[Optional: promo code, use points]
  E -->|Request| F[Tracking: Finding your driver]
  F -->|driver accepts| G[Driver card: name, car, plate, rating<br/>live car on map + ETA]
  G -->|driver arrives| H[Your driver has arrived]
  H -->|trip starts| I[On your trip — ETA to drop-off]
  I -->|trip completes| J[Rate your driver ★ + tags]
  J --> K[Points added · receipt in Activity]
  F -.->|no driver after 5 rounds| X[Cancelled: no drivers nearby — not charged]
  F & G & H -.->|Cancel| Y[Cancelled]
```

API: `POST /quotes` → `POST /jobs` → socket `job:subscribe`, `job:updated`, `driver:location` → `POST /jobs/:id/ratings`.

## 2. Customer orders food

```mermaid
sequenceDiagram
  actor Cu as Customer
  participant App as Customer app
  participant API
  actor Me as Merchant Portal
  actor Dr as Driver app
  Cu->>App: Food → pick restaurant → add items
  App->>API: POST /quotes (food) → subtotal + delivery + service fee
  Cu->>App: Place order
  App->>API: POST /jobs (status: pending_merchant)
  API-->>Me: merchant:order (New column, toast)
  Me->>API: Accept, ready in 15 min
  API->>API: status → searching, dispatch offers
  API-->>Dr: job:offer
  Dr->>API: Accept → Head to restaurant → Arrived
  Me->>API: Mark ready
  Dr->>API: Order picked up (allowed only when ready)
  Dr->>API: Mark delivered
  API-->>App: job:updated (Delivered) → rating sheet
```

Merchant can **Reject** with a reason → the order is cancelled and any points/promo are returned.

## 3. Customer sends a package

```mermaid
flowchart TD
  A[Home] -->|Package| B[Pickup + delivery address]
  B --> C[Size: small / medium / large<br/>recipient name + phone, weight, contents]
  C --> D[Courier options: Bike · Car · Van<br/>suggested from size]
  D -->|Send| E[Tracking + 4-digit delivery PIN shown to sender]
  E --> F[Courier picks up]
  F --> G[At the door: courier enters the PIN from the recipient]
  G -->|PIN correct| H[Delivered]
  G -.->|wrong PIN| G
```

## 4. Driver onboarding & verification

```mermaid
flowchart LR
  subgraph Driver app
    A[Sign up as driver] --> B[Account tab: add vehicle]
    B --> C[Submit documents:<br/>photo, license, registration, insurance<br/>+ optional TLC, background check]
    C --> D[Status: Under review]
  end
  subgraph Admin Dashboard
    E[Drivers → To review] --> F[Open driver]
    F --> G{Each document}
    G -->|Approve| H[Document approved]
    G -->|Reject + note| I[Driver notified what to fix]
    H --> J{All required approved<br/>and vehicle added?}
    J -->|yes| K[Approve driver]
  end
  D --> E
  I --> C
  K --> L[Driver notified: can go online]
```

Suspend / reinstate is available to `drivers.verify`. Changing vehicle sends an approved driver back to review.

## 5. Driver shift

```mermaid
stateDiagram-v2
  [*] --> Offline
  Offline --> Online: toggle (needs approval, vehicle, GPS)
  Online --> OfferShown: job:offer (20 s countdown, earnings shown)
  OfferShown --> Online: decline / expired / taken by someone else
  OfferShown --> OnJob: accept
  OnJob --> OnJob: Start driving → I've arrived → Start trip / Picked up
  OnJob --> Online: Complete / Delivered (PIN for packages)
  OnJob --> Online: "I can't make it" (job re-dispatched)
  Online --> Offline: toggle (blocked while on a job)
```

GPS streams every 10 m of movement while online; offline drivers stop streaming.

## 6. Merchant onboarding & daily use

1. Sign up as merchant → **Set up your store** (name, cuisines, phone, address via search/pin, prep time) → status *pending*.
2. Admin → Merchants → **Approve** (optionally set commission %).
3. Merchant builds the **Menu** (categories, items, prices, availability switch).
4. Flip **Open** in the top bar → store appears to customers.
5. **Orders** board: New → Preparing → Ready for pickup → Out for delivery (live).
6. **Insights**: sales, payout after commission, orders, average prep time, rating, top items.

## 7. Admin & Super Admin

| Task | Path | Permission |
|---|---|---|
| See today's KPIs and trends | Dashboard | analytics.read |
| Watch drivers and open jobs live | Live map | jobs.read_all |
| Find a job, see its timeline, cancel it | Jobs → row → detail | jobs.read_all / jobs.manage |
| Verify drivers | Drivers → To review | drivers.verify |
| Approve / suspend merchants, set commission | Merchants | merchants.manage |
| Suspend / reactivate any user | Users | users.manage |
| Create promo codes | Promotions | promos.manage |
| Change fares | Pricing | pricing.manage |
| Review who changed what | Audit log | audit.read |
| Edit what each role can do, create roles | Super Admin → Roles & permissions | roles.manage |
| Create admin / manager accounts | Super Admin → Staff | staff.manage |
| Launch a new city | Super Admin → Service zones (+ Pricing) | zones.manage |
| Commission, service fee, dispatch timing, reward rates | Super Admin → Platform settings | settings.manage |

## 8. Sign-in & session

```mermaid
sequenceDiagram
  participant App
  participant API
  App->>API: POST /auth/login
  API-->>App: accessToken (15 min) + refreshToken (30 days)
  App->>API: requests with Bearer accessToken
  API-->>App: 401 (expired)
  App->>API: POST /auth/refresh (rotates)
  API-->>App: new pair → original request retried automatically
  Note over App,API: Reusing an old refresh token ends every session (theft protection)
```
