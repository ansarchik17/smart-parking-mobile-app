# Smart Parking System — Prototype Screens

> **Note.** The screens below follow the final concept: one pilot parking, a scheme of its spaces, a route to the nearest free space, entry and exit marks, payment on exit, and an account with a phone number only. The PNG mockups in `screens/` (`01-parking-map.png` … `06-operator-dashboard.png`) show the earlier booking concept (several parkings, bookings, entry by license plate) and must be redrawn from these descriptions. They are not embedded here until then.

The example data below (parking name, numbers, tariff) is illustrative.

---

## Screen 1. Map

This is the first screen the driver sees. The map shows **one point: the pilot parking**, Orken Tower BC Parking on Mangilik El Ave.

The marker shows the number of free spaces from the counter:
- **7 free** (green): the counter shows free spaces.
- **No free spaces** (red): the counter is at zero.
- **Free spaces unknown** (orange, dashed outline, "?"): the gate camera or the data is unavailable, so the app does not guess.

At the bottom is a card with:
- the name and the address;
- **7 of 24 free · counter · updated 3 s ago**;
- the tariff, for example **400 ₸ / hour**;
- the button **Open scheme**.

At the very bottom is the navigation bar: **Map**, **Parking**, **Account**.

**Why it is designed this way:** the pilot has one parking, so the map only answers "where is it and are there free spaces now". The number always comes with its source and age.

---

## Screen 2. Parking scheme

The driver opens the parking and sees a scheme of all 24 spaces (A-01 … A-24), the drive lanes and the entrance.

Each space is colored by its state, with an icon so the states differ not only by color:

| State | Look |
|---|---|
| Free | Green, empty space |
| Occupied | Dark gray, car icon |
| Temporarily unavailable | Striped, lock icon |
| Unknown | Orange outline, "?" |

At the top: **Updated 2 s ago · source: cameras** and the counter **7 free**.

Tapping a space opens a small card:
- **A-07 · Free · camera · 2 s ago**
- **A-12 · Temporarily unavailable · snow removal · operator · 10:15**
- **A-19 · Unknown · camera cannot see the space · 8 s ago**
- **A-03 · Occupied · operator correction · 11:02**

If every space is unknown, a banner appears: *"No current data from the cameras. The scheme is not reliable right now."*

At the bottom is the button **Route to nearest free space**.

**Why it is designed this way:** the driver sees exactly which spaces are free and how the app knows it. An old value is never shown as current: without fresh data a space turns "Unknown".

---

## Screen 3. Route

The scheme stays on screen and the route from the entrance to the nearest free space is drawn along the drive lanes.

At the top: **Nearest free space: A-07 · 35 m from the entrance**.

If the target is taken while the driver is on the way, a message appears: *"A-07 was just taken. New route to A-09."* The route is redrawn at once.

If there are no free spaces: *"No free spaces right now"*, and no route is drawn.

**Why it is designed this way:** the driver does not circle the lot. The route points to the nearest free space but does not reserve it; the guarantee covers the number of free spaces, not a specific one.

---

## Screen 4. Entry and exit

### 4a. Entry

At the gate the driver taps **I'm entering**. Signing in is required for this step (Screen 5).

After the tap the screen shows:
- **Entry 10:42**;
- a green shield: **Free space guaranteed** · *the counter showed 7 free spaces when you entered*;
- or, if the counter was at zero: **Entry not guaranteed** · *no free spaces on the counter when you entered*;
- or, if the counter is unavailable: **Entry not guaranteed** · *free spaces unknown right now*.

Below: the time parked so far and the button **Route to nearest free space**.

For a guaranteed entry there is a small link **Couldn't find a free space?**. It sends a report to the operator.

At the bottom is the main button **I'm leaving**.

### 4b. Exit and payment

After **I'm leaving** the driver sees the amount before paying:

| | |
|---|---|
| Parked | 10:42–13:05 · 2 h 23 min |
| Tariff | 400 ₸ / hour, each started hour (example) |
| **Total** | **1 200 ₸** |

The button **Pay 1 200 ₸** opens the payment provider's page. Card details are entered only there; the app never sees them.

After the provider confirms the payment: **Paid. Have a good trip.** The receipt comes from the payment provider.

If the payment is declined or cancelled: *"Payment did not go through. Try again."* The session stays open and the amount is kept for 15 minutes.

**Why it is designed this way:** the driver pays for exactly the time parked, sees the amount before paying, and does not stand in line at a kiosk. The system never handles card data.

---

## Screen 5. Account

### Sign in
- Field **Phone number** with +7.
- Checkbox: *I agree to the processing of my phone number* with a link to the full text.
- Button **Get code**.
- Then: field for the **SMS code**, a timer before the code can be sent again, and the button **Sign in**.

### Account screen
- **Signed in** and the last digits of the phone number, kept only on this phone.
- Text: *We store only your phone number in protected form. We do not ask for your name or car number and do not keep a history of your trips.*
- Buttons **Sign out** and **Delete account**.

There is no trip history screen.

**Why it is designed this way:** the phone number is the only personal data the service needs: to tie the entry mark and the payment to a person.

---

## Screen 6. Operator panel

This is the web panel for the parking operator of the partner business center.

**Left menu:** Overview, Spaces and closures, Corrections, Action log, Data quality.

**Header:** **Orken Tower BC Parking** · *cameras updated 1 s ago*. On the right is the main button **+ Close spaces**.

**Four cards with key numbers:**

| Card | Value | What it means |
|---|---|---|
| Counter | Free 7 · Occupied 15 · Closed 2 of 24 | What drivers see on the map |
| Last reconciliation | 4 s ago · difference 1 · no change | Counter compared with the cameras every 10 s |
| Cameras | 24 of 24 space cameras · gate camera online | Health of the data sources |
| Reports from drivers | 0 "no free space" today | Highlighted in yellow when there is one |

**Live scheme:** the same scheme as in the app, with the state, source and time of every space.

**Close spaces:** the operator selects spaces (A-12, A-13), writes a **reason** (*snow removal until 12:00*). The reason is required. Closed spaces leave the counter's capacity at once.

**Corrections:** the operator can correct a **space** (A-19: Unknown → Occupied, *camera blocked by a sign*) or the **counter** (occupied 16 → 15, *car left through the service exit*). The reason is required; the camera value is kept in the log.

**Action log:**

| Time | Who | Action | Before → after | Reason |
|---|---|---|---|---|
| 10:15 | Aigerim S. | Closed A-12, A-13 | Free → Temporarily unavailable | Snow removal until 12:00 |
| 10:31 | System | Counter adjusted | Free 9 → 6 (cameras 6, difference 3) | Reconciliation |
| 11:02 | Aigerim S. | Corrected A-19 | Unknown → Occupied | Camera blocked by a sign |

**Data quality** for a chosen period: share of "unknown" time, number of corrections, number and size of counter adjustments, skipped reconciliations, detection confidence, guarantees given, "no free space" reports.

**Why it is designed this way:** the operator steps in only when automation fails, and every manual action and every automatic counter adjustment is saved with its reason. This makes the data traceable and gives the pilot its quality figures.
