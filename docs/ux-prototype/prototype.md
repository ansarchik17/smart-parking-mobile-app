# Smart Parking System — Prototype Screens

> The screens below follow the new driver and operator flow: no booking; the driver sees honest availability, drives to the nearest free space, and pays on exit. Map tiles in the mockups are schematic; the real app uses the 2GIS map.

## Driver flow at a glance
1. Open the app → city map with parking points and "free 12, occupied 8, updated 15 s ago".
2. Select the parking → schematic of 15–30 spaces colored by state.
3. "Route to the nearest free space" → route; or "no free spaces" and no route.
4. Drive and park → the schematic updates; if the target is taken on the way, the route switches to the next free space.
5. Entry → the camera reads the plate (mode A) or the driver taps "I have entered" (mode B).
6. Parking → timer.
7. Exit → "2 h 10 min, 1 000 ₸".
8. Payment through the provider (test mode).
9. "Exit allowed"; the operator's barrier screen shows "open".
10. If payment fails → "payment failed, amount due"; no second charge; the operator sees the session.

---

## Screen 1. City map

<img src="screens/01-city-map.png" alt="City map" width="300">

The first screen. A 2GIS map of Astana. In the pilot there is one parking point: the partner business center.

Under the point is the summary:
- **free 12 · occupied 8 · updated 15 s ago** (green when there are free spaces, red when there are none);
- **unknown** (gray, dashed outline, "?") when the data is older than 30 seconds. No numbers are shown then, so old data never looks current.

The map also shows **gas stations** and **EV charging stations**, each type with its own icon. A small legend at the bottom explains the icons. Layers can be turned on and off.

No sign-in is needed for this screen.

<img src="screens/01b-city-map-unknown.png" alt="City map, data unknown" width="300">

When the data is older than 30 seconds, the point shows **? unknown** with a dashed outline, and the card says that the number of free spaces is not known right now.

**Why it is designed this way:** the driver decides whether to go before leaving, and always sees how fresh the numbers are.

---

## Screen 2. Parking schematic

<img src="screens/02-parking-schematic.png" alt="Parking schematic" width="300">

The driver taps the point. The schematic shows every space (15–30) with its number and color:

| Color | State |
|---|---|
| Green | Free |
| Red | Occupied |
| Gray with a lock | Temporarily unavailable (tap shows the reason, for example "snow removal until 12:00") |
| Light gray with "?" | Unknown |

The header repeats the summary and the update time. The entrance is marked with an arrow.

At the bottom is the main button **Route to the nearest free space**.

<img src="screens/02b-no-free-spaces.png" alt="No free spaces" width="300">

If there are no free spaces, the button is replaced by the message **No free spaces** and no route is offered. Unknown spaces are not counted as free.

**Why it is designed this way:** the four states are different in color and in shape, so they are readable in bright snow light and by color-blind drivers. Unknown spaces are never shown as free.

---

## Screen 3. Route

<img src="screens/03-route.png" alt="Route" width="300">

The 2GIS route to the parking entrance, with time and distance. A card at the bottom shows the target: **Space 5 · 15 m from the entrance**, with a mini schematic where the target is outlined.

If the target becomes occupied while the driver is on the way, a banner appears, for example **Space 3 was taken. New space: 5.** The mini schematic updates. If no free space is left, the banner says **No free spaces left**, and the route is stopped.

---

## Screen 4. Sign in and vehicle

<img src="screens/04-sign-in.png" alt="Sign in" width="300">

Shown the first time the driver needs a session (before entry in mode B, or from the profile in mode A). Phone number → SMS code → license plate (for example **777 ABA 01**) → consent to processing of the phone number and plate.

---

## Screen 5. Parking session

<img src="screens/05-session.png" alt="Parking session" width="300">

After entry. At the top: the plate and **Entered at 10:05** (by camera) or **Checked in at 10:05** (by app). In the center a large timer: **2 h 10 min**. Below: the tariff **500 ₸ / hour** and the current amount.

In mode B the screen has the button **I am leaving**. In mode A the exit is recorded by the exit camera.

---

## Screen 6. Exit and payment

<img src="screens/06-payment.png" alt="Payment" width="300"> <img src="screens/06b-payment-success.png" alt="Exit allowed" width="300"> <img src="screens/06c-payment-failed.png" alt="Payment failed" width="300">

After the exit is recorded: **2 h 10 min · 1 000 ₸** and the button **Pay 1 000 ₸**. The button opens the payment provider's page. A **Test mode** badge reminds that no real money is charged.

Results:
- **Exit allowed** (green): payment succeeded. The barrier screen at the exit shows "open".
- **Payment failed · amount due 1 000 ₸** (red): exit is not allowed. The driver can try again; the same session is never charged twice. Text: "The operator can see your session and will help you."

---

## Screen 7. Operator panel: overview

<img src="screens/07-operator-overview.png" alt="Operator overview" width="800">

**Left menu:** Overview, Sessions, Closures, Corrections, Audit log, Quality report, Barrier screen.

**Header:** parking name and **camera data updated 3 s ago** (turns red after 30 s).

**Counters:** Free 12 · Occupied 8 · Unavailable 2 · Unknown 0 · Open sessions 9.

**Schematic** with the same colors as the driver app. Clicking a space opens: state, source, time, and actions **Close with reason** and **Correct state with reason**.

**Open sessions:** plate, entry time, duration, state.

---

## Screen 8. Operator panel: sessions that need attention

<img src="screens/08-operator-sessions.png" alt="Sessions that need attention" width="800">

| Plate | Entry | Problem | Actions |
|---|---|---|---|
| — | 12:02 | Plate not recognized | Enter plate |
| 482 BCD 02 | 09:10 → 12:15 | Payment failed, 1 500 ₸ due, not charged | Allow exit / Close |
| 125 KTA 01 | yesterday 18:40 | No exit recorded | Close |

Every action needs a **reason** and is written to the audit log. **Allow exit** shows "open" on the barrier screen.

---

## Screen 9. Barrier screen (simulated)

<img src="screens/09-barrier.png" alt="Barrier screen" width="800">

A full-screen page shown at the exit. By default: **CLOSED** (red). After a successful payment or an operator's allow: **OPEN · 777 ABA 01** (green) for 30 seconds, then back to closed.

---

## Screen 10. Audit log and quality report

<img src="screens/10-operator-report.png" alt="Quality report" width="800">

**Audit log:** who, when, what, before/after, reason. Entries cannot be edited or deleted.

**Quality report** for a chosen period:
- share of time with Unknown state;
- number of manual corrections;
- number of failed plate recognitions;
- number of failed payments and of sessions resolved by the operator.

**Why it is designed this way:** the operator steps in only when automation fails, and every manual action has a reason. This gives the pilot data on how reliable the system really is.
