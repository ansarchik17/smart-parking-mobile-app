# Smart Parking System — Prototype Screens

> The screens follow the pilot concept: one connected parking; a camera above each space; a gate camera that counts cars; a count guarantee instead of booking; entry and exit marked in the app; real payment through a provider. Map tiles in the mockups are schematic; the real app uses the 2GIS map.

## Driver flow at a glance
1. Open the app → map with one point, the pilot parking: "free 12, occupied 8, updated 3 s ago".
2. Select the parking → schematic of 15–30 spaces colored by state, with source and time.
3. "Route to the nearest free space" → path to the nearest Free space; or "no free spaces".
4. "I have entered" → "Space guaranteed" if the counter was above zero.
5. Parking → timer and current amount.
6. "I am leaving" → "2 h 10 min, 1 000 ₸" → pay through the provider → "Paid" and a receipt.
7. Payment failed → "payment failed, amount due"; try again; never charged twice.

---

## Screen 1. Map

<img src="screens/01-city-map.png" alt="Map" width="300">

A 2GIS map of Astana with **one point**: the pilot parking at the partner business center. Under it is the summary from the free-space counter:
- **free 12 · occupied 8 · updated 3 s ago**;
- **unknown** (gray, dashed outline, "?") when the parking has sent nothing for more than 10 seconds. No numbers are shown then.

No sign-in is needed.

<img src="screens/01b-city-map-unknown.png" alt="Map, data unknown" width="300">

**Why:** the driver decides whether to go before leaving and always sees how fresh the numbers are.

---

## Screen 2. Parking schematic

<img src="screens/02-parking-schematic.png" alt="Parking schematic" width="300">

Every space (15–30) with its number and color:

| Color | State |
|---|---|
| Green | Free |
| Red with a car | Occupied |
| Gray with a lock | Temporarily unavailable (the reason is shown, for example "snow removal until 16:00") |
| White, dashed, "?" | Unknown: the camera is not sure, cannot see the space, or has sent nothing for 10 s |

Tapping a space shows its **source** (camera C-15, operator, system), the reason for Unknown, and the **time of the last update**. The main button is **Route to the nearest free space**.

<img src="screens/02b-no-free-spaces.png" alt="No free spaces" width="300">

With no Free space, there is no route, and the app warns that an entry now is **not guaranteed**. Unknown spaces are never counted as free.

**Why:** the four states differ in color and shape, so they are readable in bright snow light and by color-blind drivers.

---

## Screen 3. Route

<img src="screens/03-route.png" alt="Route" width="300">

A 2GIS route to the parking entrance and, inside the parking, the path from the entrance to the target on the schematic: **Space 5 · 15 m from the entrance**, with its source and time.

If the target is taken on the way, a banner says **Space 3 was taken. New space: 5.** The target is a suggestion, not a booking.

---

## Screen 4. Sign in

<img src="screens/04-sign-in.png" alt="Sign in" width="300">

Shown only when the driver wants to mark entry. Phone number → SMS code → consent. A card lists what is stored: **phone number only**; no name, no car number, no trip history; card data stays with the payment provider.

---

## Screen 5. Parking session

<img src="screens/05-session.png" alt="Parking session" width="300">

After **I have entered**: the guarantee status. Green **Space guaranteed** when the counter was above zero at entry ("you entered at 10:05 when 6 spaces were free"); otherwise "No free spaces at entry, no guarantee". The guarantee is for *a* free space, not a specific one.

A large timer (**2 h 10 min**), the tariff (**500 ₸ / hour**, first 15 min free) and the current amount. Main button: **I am leaving**. A link **Could not find a free space?** reports a guarantee violation to the operator.

---

## Screen 6. Exit and payment

<img src="screens/06-payment.png" alt="Payment" width="300"> <img src="screens/06b-payment-success.png" alt="Paid" width="300"> <img src="screens/06c-payment-failed.png" alt="Payment failed" width="300">

After **I am leaving**: **2 h 10 min · 1 000 ₸** and **Pay 1 000 ₸**. The button opens the provider's payment page; the card is entered there and not stored by the system. This is a real payment to the partner's merchant account.

Results:
- **Paid** (green): the provider's receipt; the session is closed and unlinked from the account, so no trip history is kept.
- **Payment failed · amount due 1 000 ₸** (red): nothing charged; try again; the same session is never charged twice.

---

## Screen 7. Operator panel: overview

<img src="screens/07-operator-overview.png" alt="Operator overview" width="800">

**Menu:** Overview, Closures, Corrections, Action log, Quality report.

**Counters:** counter (free), cameras (free), occupied, unavailable / unknown, and the **last reconciliation** (time, difference, kept/adjusted/skipped).

**Spaces** with the same colors as the driver app; a click shows state, source, time and the actions *Close with reason* and *Correct with reason*.

**Needs attention:** guarantee violations, counter adjustments, cameras with long Unknown periods.

---

## Screen 8. Closures and corrections

<img src="screens/08-operator-corrections.png" alt="Closures and corrections" width="800">

Close spaces with a **required reason** and an optional end time. Correct a space state (the detected value is kept, the correction expires after 15 minutes) or the **counter**, always with a reason. Active closures can be reopened.

---

## Screen 9. Action log

<img src="screens/09-operator-log.png" alt="Action log" width="800">

Who (operator, `system`, driver report), when, what, before → after, reason. Automatic reconciliation results and counter adjustments appear next to operator actions. Entries cannot be edited or deleted.

---

## Screen 10. Data quality report

<img src="screens/10-operator-report.png" alt="Quality report" width="800">

For a chosen period:
- share of time with Unknown state, per space and camera, with the main reason;
- number of corrections (space and counter);
- reconciliation runs, adjustments, skips and the largest difference;
- guarantee violations out of guaranteed entries;
- failed payments.

**Why:** the operator steps in only when automation fails, every manual action has a reason, and the pilot gets data on how reliable the system really is.
