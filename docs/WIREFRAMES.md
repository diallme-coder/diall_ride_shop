# SwiftRide — Wireframes

Low-fidelity layouts of the key screens, matching what the Flutter apps implement. Every screen supports
**light and dark mode** (toggle in the top bar or Account). Phones use a bottom navigation bar; at ≥ 840 px
it becomes a side rail, and at ≥ 1200 px an extended rail with labels. Map + panel screens put the map on top
on phones and side by side on tablets and desktops.

---

## Customer app

### Home
```
┌──────────────────────────────┐
│ Home                    ◐    │
├──────────────────────────────┤
│ Hi Maya 👋                   │
│ Where to today?              │
│ ┌──────────────────────────┐ │
│ │ 🚗  Finding your driver   │ │  ← active job banner (tap → Tracking)
│ │ Ride SR100042 · to …  Track│ │
│ └──────────────────────────┘ │
│ ┌──────────────────────────┐ │
│ │ [🚗] Ride                 │ │
│ │      Get there fast     > │ │
│ └──────────────────────────┘ │
│ ┌──────────────────────────┐ │
│ │ [🍴] Food                 │ │
│ │      Local restaurants  > │ │
│ └──────────────────────────┘ │
│ ┌──────────────────────────┐ │
│ │ [📦] Package              │ │
│ │      Send across town   > │ │
│ └──────────────────────────┘ │
│ ★ 340 points · Silver member │
├──────────────────────────────┤
│  ⌂ Home  🧾 Activity  🎁  👤 │
└──────────────────────────────┘
```

### Book a ride
```
┌──────────────────────────────┐
│ ← Book a ride                │
│ ┌──────────────────────────┐ │
│ │        [ MAP ]           │ │  green pin = pickup, red = drop-off,
│ │   ●────────────────●     │ │  teal line = route
│ └──────────────────────────┘ │
│ ◉ 1560 Broadway, New York ✎ │
│ ─────────────────────────── │
│ 📍 Brooklyn Bridge Park    ✎ │
│ 4.6 mi · about 21 min        │
│ ┌──────────────────────────┐ │
│ │ 🚗 SwiftRide      $23.00 │ │  ← selected (outlined)
│ │ Affordable everyday rides │ │
│ ├──────────────────────────┤ │
│ │ 🚗 Comfort        $31.40 │ │
│ ├──────────────────────────┤ │
│ │ 🚐 SwiftRide XL   $39.10 │ │
│ └──────────────────────────┘ │
│ 🏷 Add promo code          > │
│ ★ Use reward points     [ ○] │
│ 💵 Payment: Cash (card soon) │
│ [ Request SwiftRide · $23.00 ]│
└──────────────────────────────┘
```

### Address picker
```
┌──────────────────────────────┐
│ ✕ Where to?                  │
│ 🔍 [ brooklyn bri|        ]  │
│ 📍 Brooklyn Bridge Park      │
│    Brooklyn, NY, USA         │
│ 📍 Brooklyn Bridge           │
│ ─── (empty search) ───       │
│ ⌖  Use my current location   │
│ 📌 Choose on the map         │
│ ⌂  Home · 12 Pine St         │
│ 💼 Work · 1 Liberty Plaza    │
└──────────────────────────────┘
```

### Tracking (ride / food / package)
```
┌──────────────────────────────┐
│ ← Ride SR100042              │
│ ┌──────────────────────────┐ │
│ │   [ MAP  🚗→ ●  📍 ]      │ │  driver marker rotates with heading
│ └──────────────────────────┘ │
│ On the way to pickup         │
│ Driver is about 4 min away   │
│ ▰▰▰▰▰▰▱▱▱▱▱▱▱▱▱▱▱▱▱▱       │
│ Requested  On the way  Trip  Arrived
│ ┌──────────────────────────┐ │
│ │ (A) Ana R.      [ABC123] │ │
│ │ Black Toyota Camry ★4.9  │ │
│ └──────────────────────────┘ │
│ 📞 Driver phone  +1 212 …    │
│ ◉ Pickup   1560 Broadway     │
│ 📍 Drop-off Brooklyn Bridge…  │
│ 💵 Estimated  $23.00         │
│ [ ✕ Cancel ]                 │
└──────────────────────────────┘
 Package: + "Delivery PIN — 4821" card
 Food:    + restaurant card with items and kitchen status chip
 Completed → bottom sheet: ★★★★★, tag chips, comment, [Submit rating]
```

### Food: restaurants → menu → checkout
```
┌──────────────────────────────┐   ┌──────────────────────────────┐
│ ← Food delivery              │   │ ← Menu                       │
│ 🔍 Search restaurants…       │   │ Midtown Kitchen              │
│ (American)(Pizza)(Halal)(…)  │   │ Burgers, bowls and salads    │
│ ┌──────────────────────────┐ │   │ ★4.8 · 120 ratings · 250 W…  │
│ │(🍴) Midtown Kitchen       │ │   │ Burgers                      │
│ │ American · Healthy        │ │   │ Classic Smash Burger   [ + ] │
│ │ ★4.8  25–40 min  0.3 mi   │ │   │ Double patty… $12.95         │
│ └──────────────────────────┘ │   │ Veggie Burger      [−] 2 [+] │
│ ┌──────────────────────────┐ │   │ Bowls …                      │
│ │(🍕) Luigi's   [Closed]    │ │   │                              │
│ └──────────────────────────┘ │   │ [🛍 View basket (2) · $25.90]│
│ [🛍² Checkout · $25.90]      │   └──────────────────────────────┘
└──────────────────────────────┘
┌──────────────────────────────┐
│ ← Checkout · Midtown Kitchen │
│ 📍 Delivery address   ✎      │
│ Your order                   │
│ 2 × Veggie Burger    $23.90  │
│ [Notes for restaurant…]      │
│ Summary                      │
│ Subtotal $23.90 · Delivery $3.49 · Service $1.20
│ Total                $28.59  │
│ 🏷 Promo · ★ Points · 💵 Cash │
│ [        Place order       ] │
└──────────────────────────────┘
```

### Activity · Rewards · Account
```
Activity                       Rewards                         Account
┌───────────────────────────┐ ┌───────────────────────────┐ ┌───────────────────────────┐
│ 🚗 Brooklyn Bridge Park    │ │ ┌───────────────────────┐ │ │ (M) Maya Diallo        ✎  │
│ Dec 5, 6:10 PM · SR100042 │ │ │ Silver member         │ │ │ maya@… · +1 …             │
│              $23.00 [Done]│ │ │ 340 points            │ │ ├───────────────────────────┤
│ 🍴 Midtown Kitchen         │ │ │ Worth $3.40 off       │ │ │ Saved places        + Add │
│              $28.59 [Live]│ │ │ ▰▰▰▰▱▱ 160 to Gold    │ │ │ ⌂ Home · 12 Pine St    🗑 │
│ 📦 41 Ave B               │ │ └───────────────────────┘ │ ├───────────────────────────┤
│        $12.10 [Cancelled] │ │ How it works · History     │ │ ◐ Appearance [Auto|Light|Dark]
└───────────────────────────┘ └───────────────────────────┘ │ ⎋ Sign out                 │
                                                              └───────────────────────────┘
```

---

## Driver app

### Drive (offline → offer → active job)
```
┌──────────────────────────────┐  ┌──────────────────────────────┐  ┌──────────────────────────────┐
│ Drive                   ◐    │  │ ┌──────────────────────────┐ │  │ ┌──────────────────────────┐ │
│ ┌──────────────────────────┐ │  │ │ 🚗 New ride request ⏱14s │ │  │ │ Ride SR100042 [Arriving] │ │
│ │          [ MAP ]         │ │  │ │ Earn $18.40               │ │  │ │ Pickup                    │ │
│ └──────────────────────────┘ │  │ │ 0.4 mi to pickup ·        │ │  │ │ 1560 Broadway             │ │
│ ⏳ Application under review   │  │ │ trip 4.6 mi, 21 min       │ │  │ │ 👤 Maya · +1 212 …        │ │
│ ┌──────────────────────────┐ │  │ │ ◉ 1560 Broadway           │ │  │ │ [      I've arrived     ] │ │
│ │ You're offline     [ ○ ] │ │  │ │ 📍 Brooklyn Bridge Park    │ │  │ │ I can't make it           │ │
│ │ Go online to receive…    │ │  │ │ [Decline] [   Accept    ] │ │  │ └──────────────────────────┘ │
│ └──────────────────────────┘ │  │ └──────────────────────────┘ │  │ Food: "Waiting for the        │
│ [$124.50 Today] [7 Jobs]     │  └──────────────────────────────┘  │ restaurant…" until READY      │
├──────────────────────────────┤                                    │ Package: [Mark delivered] →   │
│ 🧭 Drive  💰 Earnings  🪪 Acct│                                    │ PIN dialog                    │
└──────────────────────────────┘                                    └──────────────────────────────┘
```

### Earnings · Account (onboarding)
```
Earnings                                  Account
┌───────────────────────────────────────┐ ┌───────────────────────────────────────┐
│ [ 7 days | 30 days ]                   │ │ (A) Ana R.   ★4.9 · 312 jobs  [Approved]│
│ [You earned $842] [Jobs 46] [Fares $…] │ │ Vehicle                       Change   │
│ Daily earnings                         │ │ SwiftRide · Black Toyota Camry · ABC123│
│ ▁▃▅▂▇█▆                                │ │ Documents                              │
│ Recent jobs                            │ │ Profile photo        Approved  Replace │
│ 🚗 Brooklyn Bridge Park  [Completed]   │ │ Driver's license     Pending   Replace │
└───────────────────────────────────────┘ │ Insurance            Not uploaded Upload│
                                          │ TLC license (optional) …                │
                                          │ ◐ Theme · ⎋ Sign out                    │
                                          └───────────────────────────────────────┘
```

---

## Merchant Portal (web)

### Orders board (desktop)
```
┌───────┬─────────────────────────────────────────────────────────────────────────────────────┐
│ ⚡ Mid │ Orders                                         Open [●]   ◐   ⎋                       │
│ town  ├──────────────────┬───────────────────┬───────────────────┬───────────────────────────┤
│       │ 🆕 New        2  │ 🍲 Preparing    1  │ 🛍 Ready for pickup│ 🛵 Out for delivery    1  │
│ 🧾 Ord │ ┌──────────────┐ │ ┌───────────────┐ │                   │ ┌────────────────────────┐ │
│ 🍽 Menu│ │SR100051 ·2min│ │ │SR100049  $31.80│ │   No orders       │ │SR100047         $18.40 │ │
│ 📈 Ins │ │Maya   $25.90 │ │ │2 × Poke Bowl   │ │                   │ │Courier: Ana · On the   │ │
│ 🏪 Stor│ │2 × Veggie Bur│ │ │Finding courier…│ │                   │ │way to you              │ │
│       │ │[Reject][Accept]│ │[Start][Mark ready]│                  │ └────────────────────────┘ │
└───────┴──────────────────┴───────────────────┴───────────────────┴───────────────────────────┘
 Accept → "Ready in about…" 10 / 15 / 20 / 30 / 45 min      Phones: the same four columns as tabs
```

### Menu · Insights · Store
```
Menu                                   Insights                               Store
┌───────────────────────────────────┐ ┌───────────────────────────────────┐ ┌──────────────────────────────┐
│ 6 items in 3 categories [New cat.]│ │ [7d|30d|90d]                       │ │ Status: Approved · 15%  [✔]  │
│ Burgers                        ⋮  │ │ [Sales][Payout][Orders][Cancelled] │ │ Store name  [Midtown Kitchen]│
│ (●) Classic Smash  $12.95 · …  ✎🗑│ │ [Avg prep 14 min][Rating 4.8]      │ │ Description […]              │
│ (○) Veggie Burger  sold out    ✎🗑│ │ Daily sales ▁▂▅▃▇▆█                │ │ Cuisines [American, Healthy] │
│ Bowls …                           │ │ Top items ███████ Smash 84 sold    │ │ Prep time [15]               │
│                      [+ Add item] │ │           ████ Poke 51 sold        │ │ Address 250 W 43rd St  Change│
└───────────────────────────────────┘ └───────────────────────────────────┘ │ [      Save changes      ]   │
                                                                             └──────────────────────────────┘
```

---

## Admin Dashboard (web)

### Dashboard
```
┌─────────────┬──────────────────────────────────────────────────────────────────────────────┐
│ ⚡ SwiftRide │ Dashboard                          Jane Doe · Admin   ◐   ⎋                   │
│   Admin     ├──────────────────────────────────────────────────────────────────────────────┤
│ ▣ Dashboard │ Today                                                                    ⟳  │
│ 🗺 Live map │ [Jobs today 412] [Completed 380] [Bookings $9,240] [Active now 23]           │
│ 🧾 Jobs     │ [Drivers online 61] [Drivers to review 7] [Docs to review 12] [Merchants 2]  │
│ 🪪 Drivers  │ [Customers 18,204] [Drivers 640] [Live merchants 96] [New users 7d 812] …    │
│ 🏪 Merchants│ Trends                                              [7d | 30d | 90d]          │
│ 👥 Users    │ ┌ Jobs per day ───────────────┐ ┌ Gross bookings per day ──────────────┐     │
│ 🏷 Promos   │ │ ▃▄▅▆▅▇█▆▇█                  │ │ ▃▄▅▆▅▇█▆▇█                          │     │
│ 💲 Pricing  │ └─────────────────────────────┘ └──────────────────────────────────────┘     │
│ 🕘 Audit    │ ┌ By service ─────────────────┐ ┌ Top merchants ───────────────────────┐     │
│ 🛡 Super    │ │ Ride    █████████ 7,210     │ │ Midtown Kitchen ██████ $12,400       │     │
│   Admin     │ │ Food    █████ 3,904         │ │ Luigi's         ████ $8,120          │     │
│             │ │ Package ██ 1,120            │ └──────────────────────────────────────┘     │
│             │ └─────────────────────────────┘ Demand by hour · Top cancellation reasons    │
└─────────────┴──────────────────────────────────────────────────────────────────────────────┘
 Navigation items appear only if the signed-in role has the permission.
```

### Live map · Driver verification
```
Live map                                                Driver detail
┌──────────────────────────────────────┬──────────────┐ ┌──────────────────────────────────────────┐
│                                      │ ● Live        │ │ (A) Ana R.  ana@…  Joined Nov 2 [Pending]│
│   🚗   🚗      📍waiting              │ 61 online·23  │ │ Vehicle: SwiftRide · Black Camry · ABC123│
│        🚗           🚗                │ busy          │ │ Documents          All required approved │
│   🚗        📍waiting      🚗          │ SR100051 ·    │ │ Driver's license  https://…  [✕] [✔]     │
│                                      │ Finding…  6:02│ │ Insurance         https://…  Approved    │
│                                      │ SR100049 · On │ │ …                                         │
│                                      │ your trip 5:58│ │ [✔ Approve driver] [⛔ Reject application]│
└──────────────────────────────────────┴──────────────┘ └──────────────────────────────────────────┘
```

### Super Admin Panel
```
┌──────────────────────────────────────────────────────────────────────────────────────────┐
│ [🛡 Roles & permissions] [👥 Staff] [🗺 Service zones] [⚙ Platform settings]             │
├──────────────────────────────────────────────────────────────────────────────────────────┤
│ Tick what each role may do. Super Admin always has every permission.      [+ New role]  │
│ Permission        Super Admin  Admin  Manager  Merchant  Driver  Customer  Support Agent │
│ analytics.read        ☑         ☑       ☑        ☐        ☐        ☐          ☐         │
│ drivers.verify        ☑         ☑       ☑        ☐        ☐        ☐          ☐         │
│ users.manage          ☑         ☑       ☐        ☐        ☐        ☐          ☑         │
│ roles.manage          ☑         ☐       ☐        ☐        ☐        ☐          ☐         │
│ …                                                                                        │
│                     Locked     [Save]  [Save]   [Save]   [Save]   [Save]   [Save] 🗑     │
└──────────────────────────────────────────────────────────────────────────────────────────┘
 Staff: list + [Add staff] (name, work email, temporary password 12+, role chips)
 Zones: list with active switch + [New zone] (name, city, currency, time zone, boundary corners)
 Settings: Commission · Service fee · Dispatch (radius, offer timeout, rounds, batch) · Rewards · Support
```

### Sign-in (all apps)
```
Desktop (≥ 900 px)                                         Phone
┌─────────────────────────────┬──────────────────────────┐ ┌──────────────────────────┐
│  ⚡                          │ [⚡] SwiftRide        ◐  │ │ [⚡] SwiftRide        ◐  │
│  SwiftRide                   │ Welcome back             │ │ Welcome back             │
│  Rides, food and packages.   │ [ Sign in | Create acct ]│ │ [ Sign in | Create acct ]│
│  ✓ Book a ride in seconds    │ ✉ Email or phone         │ │ ✉ Email or phone         │
│  ✓ Order from local spots    │ 🔒 Password          👁  │ │ 🔒 Password          👁  │
│  ✓ Earn points every trip    │ [        Sign in       ] │ │ [        Sign in       ] │
└─────────────────────────────┴──────────────────────────┘ └──────────────────────────┘
 Admin sign-in has no "Create account": staff accounts are created by a Super Admin.
```
