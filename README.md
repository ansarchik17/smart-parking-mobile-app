# Smart Parking (working name: Turaq)

Smart parking for **one pilot parking of a business center in Astana**. The app shows a map with the one connected parking. Inside it, a schematic of the spaces: a camera above each space detects whether it is occupied. The driver sees the free spaces and a route to the nearest one. On exit the driver pays for the stay in the app with a real payment through a payment provider.

> "free 12, occupied 8, updated 3 s ago". Every space shows where its state comes from and when it was updated. If a camera is not sure or cannot see the space, the app says **"unknown"**, not "free".

**Status:** preparing a pilot at one partner business center.

---

## Contents

- [Problem](#problem)
- [Who it's for](#who-its-for)
- [App screens](#app-screens)
- [What the system does](#what-the-system-does)
- [Driver flow](#driver-flow)
- [Operator flow](#operator-flow)
- [Space states](#space-states)
- [Counter, guarantee and reconciliation](#counter-guarantee-and-reconciliation)
- [Architecture](#architecture)
- [Competitors](#competitors)
- [Pilot metrics](#pilot-metrics)
- [Risks and open questions](#risks-and-open-questions)
- [Documents](#documents)
- [Team](#team)
- [Working with the repository](#working-with-the-repository)

---

## Problem

**Drivers** cannot know before arriving whether there is a free space at the business center. Map apps show where parkings are, not whether a space is free now; where a number is shown, its age is unknown. In Astana snow, snow removal and short daylight change the number of usable spaces within hours. The result is useless trips and searching inside a full parking, and even after entering the driver is not sure a space is left.

**Parking operators** close spaces for snow or repairs and fix camera errors, but cannot see how reliable the data shown to drivers is.

## Who it's for

| Segment | Who | What they get |
|---|---|---|
| Drivers | Visitors and employees of the business center | Free spaces with source and time, route to the nearest free space, a guaranteed space after entry, payment on exit |
| Partner | Business center owner or parking operator | Closures and corrections with reasons, action log, data quality report, payments to its merchant account |

## App screens

1. **Map with one point:** the pilot parking.
2. **Parking schematic** of 15–30 spaces. Each space is colored by state: free, occupied, temporarily unavailable, unknown. The source and time of the last update are shown.
3. **Route** to the nearest free space on the schematic.
4. **Entry and exit:** the driver marks entry in the app; on exit sees the amount and pays.
5. **Account** with a phone number and an SMS code. **Name, car number and trip history are not stored.**

## What the system does

- **Space cameras.** A camera above each space detects occupancy about once per second. If the camera is not sure or cannot see the space, the state is "unknown".
- **Counter of free and occupied spaces.** A camera above the gate counts a car only when it crosses the entry or exit line, taking the direction into account.
- **Count guarantee.** A driver who entered while the counter was above zero is guaranteed a free space. The guarantee is about the **number** of spaces, not a specific space.
- **Reconciliation every 10 seconds.** If the counter differs from the cameras by more than 2 spaces, it is set to the camera value and the discrepancy is written to the log.
- **Payment.** Parking time runs from the entry mark to the exit mark, at the parking's tariff. Payment is made by an external provider; the system stores no cards or card data.
- **Operator panel.** Closing spaces with a reason, corrections with a reason, action log, data quality report.

**No booking.** No specific space is reserved; the only promise is the count guarantee.

## Driver flow

1. Open the app → map with the parking and "free 12, occupied 8, updated 3 s ago" (or "unknown").
2. Select the parking → schematic; tap a space to see its source and time.
3. "Route to the nearest free space" → nearest Free space highlighted with the path from the entrance; none → "no free spaces".
4. Enter and tap **"I have entered"** → "Space guaranteed" if the counter was above zero.
5. Park; if the target was taken on the way, the app suggests the next free space.
6. The app shows the time and the current amount.
7. Tap **"I am leaving"** → "2 h 10 min, 1 000 ₸" → pay on the provider's page → "Paid" and a receipt.
8. Payment failed → "payment failed, amount due"; try again; never charged twice.
9. Guaranteed but found no space → **"I could not find a free space"**; the operator sees it immediately.

## Operator flow

1. See all spaces with state, source and time; the counter vs. the camera count; the last reconciliation.
2. Close a space with a reason (snow, repair) and reopen it.
3. Correct a wrong space state or the counter, with a reason.
4. Read the action log and the quality report: share of "unknown", corrections, reconciliation discrepancies, guarantee violations, failed payments.

```
Driver app             Platform                          Site
   |  map, schematic     |  space states (source, time)     |  camera above each space
   |<--------------------|<---------------------------------|  (edge device, CNN, ~1/s)
   |                     |  gate crossings in / out         |  gate camera
   |  "I have entered"   |<---------------------------------|  (counts, no plates)
   |-------------------->|  counter, guarantee,             |
   |  "Space guaranteed" |  reconciliation every 10 s       |
   |<--------------------|                                  |
   |  "I am leaving"     |                                  |
   |-------------------->|---- payment provider ------>     |
   |  "Paid" + receipt   |<--- signed webhook: paid --      |
   |<--------------------|                                  |
```

## Space states

| State | Meaning |
|---|---|
| Free | The latest valid reading of the space camera shows the space empty |
| Occupied | The latest valid reading shows a vehicle |
| Temporarily unavailable | Closed by the operator (snow, repair), with a reason |
| Unknown | The camera is not sure, cannot see the space, or sent nothing for more than 10 s |

Every state shows its **source** (camera, operator, system) and **time**. The last known value is never shown as current.

## Counter, guarantee and reconciliation

| Event | Counter |
|---|---|
| Start | = number of Free spaces from the cameras |
| Car crosses the entry line (direction in) | − 1, never below 0; the entry is **guaranteed** if the counter was above 0 |
| Car crosses the exit line (direction out) | + 1, never above the number of open spaces |
| Every 10 s, counter and cameras differ by more than 2 | Counter := camera value; discrepancy logged |

The counter, unlike the cameras, already includes cars that have entered but are still driving to a space; the cameras stop the counter from drifting.

## Architecture

```
┌──────────────────┐   ┌──────────────────┐
│ Driver app       │   │ Operator panel   │
│ (2GIS map)       │   │ (web)            │
└────────┬─────────┘   └────────┬─────────┘
         │   HTTPS REST + WSS   │
         └──────────┬───────────┘
            ┌───────▼────────┐
            │  Backend       │── payment provider (real payments)
            │  (Kazakhstan)  │── SMS gateway
            └───┬────────┬───┘
                │        │
        ┌───────▼──┐  ┌──▼───────────────────────────┐
        │PostgreSQL│  │ Edge device at the parking   │
        │          │  │ CNN per space, gate counter, │
        └──────────┘  │ offline outbox               │
                      └──────────────────────────────┘
```

**Backend modules:** ingest, status engine (freshness), counter and reconciler, realtime hub, auth (operators; drivers by phone + SMS), closures, corrections, sessions, tariffs, payments, action log, reports, layout and devices.

Details: [`docs/06-architecture/architecture.md`](docs/06-architecture/architecture.md).

## Competitors

| | Free spaces | Per space, source and time, "unknown" | Route to a space | Guarantee after entry | Payment | Driver data |
|---|---|---|---|---|---|---|
| 2GIS / Yandex Maps | Locations only | No | To the parking | No | No | — |
| UIMS Parking | Count | Not stated | No | No | Yes | To be checked |
| Parqour | No | — | No | No | Yes | Plate |
| **Turaq (this project)** | Yes | **Yes** | **Yes, with re-routing** | **Yes, count guarantee** | Yes, real | **Phone only** |

Details: [`docs/03-systems_comparison/systems_comparison.md`](docs/03-systems_comparison/systems_comparison.md).

## Pilot metrics

| Group | Metric |
|---|---|
| Main (thesis) | Useless trips compared with a baseline period without the app |
| Convenience | Time from arrival to parking; re-routes per trip; time to pay |
| Detection | Accuracy day / night / snow, false-free rate, CNN vs. SVM |
| Counter | Gate counting accuracy; counter error with and without reconciliation; adjustments per day |
| Guarantee | Guarantee violations (target 0) |
| Payments | Failed payments; double charges (must be 0) |
| Data quality | Share of "unknown", corrections |

Details: [`docs/08-verification_plan/vreification_plan.md`](docs/08-verification_plan/vreification_plan.md).

## Risks and open questions

- **Cameras.** 15–30 space cameras and a gate camera must be mounted with the partner's permission, power and network.
- **Snow and night.** Accuracy may drop; the system shows "unknown" instead of guessing.
- **Gate counting** can miss or double count cars; reconciliation every 10 s corrects the counter and logs it.
- **Guarantee.** A wrong counter can break the guarantee; violations are reported by drivers and measured.
- **Real payments** need the partner's merchant agreement with the provider.
- **Personal data.** Only phone numbers, with consent, hosted in Kazakhstan.

## Documents

| # | Document |
|---|---|
| 01 | [Proposal](docs/01-proposal/proposal.md) |
| 02 | [Literature review](docs/02-literature_review/literature_review.md) |
| 03 | [Systems comparison](docs/03-systems_comparison/systems_comparison.md) |
| 04 | [Technology comparison](docs/04-technology_comparison/technology_comparison.md) |
| 05 | [Requirements](docs/05-requirements/requirements.md) |
| 06 | [Architecture](docs/06-architecture/architecture.md) |
| 07 | [Project management and risks](docs/07-project_management_and_risks/project_management_and_risks.md) |
| 08 | [Verification plan](docs/08-verification_plan/vreification_plan.md) |
| — | [UX prototype](docs/ux-prototype/prototype.md), [diagrams](diagrams/) |

## Team

| Member | Responsibilities |
|---|---|
| **Ansar** | Backend, system architecture, counter and reconciliation, sessions and payments |
| **Bigali** | Frontend, machine learning (space classifier, gate counter) |

## Working with the repository

- Pull the latest changes before starting work: `git pull`.
- Everyone works in their own branch; changes reach `main` through pull requests.
