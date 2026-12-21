# Smart Parking (working name: Turaq)

A smart parking pilot for one business center in Astana: the driver sees how many spaces are free **and how fresh that data is**, drives to the nearest free space, and pays on exit.

> "N of M free", with the time of the last update. If the data is stale or the camera does not respond, the app says **"unknown"**, not "free".

**Status:** preparing a pilot at one partner business center.

---

## Contents

- [Problem](#problem)
- [Who it's for](#who-its-for)
- [Solution](#solution)
- [Driver flow](#driver-flow)
- [Operator flow](#operator-flow)
- [Space states](#space-states)
- [Architecture](#architecture)
- [Competitors](#competitors)
- [Pilot metrics](#pilot-metrics)
- [Risks and open questions](#risks-and-open-questions)
- [Documents](#documents)
- [Team](#team)
- [Working with the repository](#working-with-the-repository)

---

## Problem

**Drivers** cannot know in advance whether there is a usable space at the building they need. Availability data goes stale, and in Astana snow, snow removal and short daylight change quickly how many spaces can really be used. The result is useless trips to a full parking.

**Parking operators** need to close spaces for snow or repairs, fix camera errors, handle entries the camera could not read and payments that failed, and see how reliable their data is.

**What people use today:** 2GIS and Yandex Maps, the city parking service, Parqour for payment and barrier, showing up and hoping for the best, calling security.

## Who it's for

| Segment | Who | What they get |
|---|---|---|
| Drivers | Visitors and employees of the business center | Honest free-space count with its age, route to the nearest free space, simple payment on exit |
| Partners | Business center owners and managers, parking operators | Control of closures and corrections, problem-session queue, data quality report |

**Early adopters:** tenants, employees and visitors of one partner business center.

## Solution

- **2GIS city map** with the parking point: "free 12, occupied 8, updated 15 s ago", or "unknown" after 30 s. Gas stations and EV chargers, each with its own icon.
- **Space schematic** (15–30 spaces): free, occupied, temporarily unavailable, unknown.
- **Route to the nearest free space**, re-routed if the space is taken on the way. No free spaces → "no free spaces", no route.
- **Entry and exit** by license plate recognition, or by a tap in the app if the partner has no gate cameras.
- **Parking timer**, amount by tariff, **payment** through a provider (test mode, no real money).
- **Simulated barrier:** after payment the operator screen shows "open".
- **Small CNN** for space occupancy by day, at night and in snow, compared with a classical **SVM**.
- **Operator panel:** closures with a reason, corrections, problem sessions, audit log, data quality report.

**No booking.** The app does not reserve spaces; it shows the current state honestly.

## Driver flow

1. Open the app → map with "free 12, occupied 8, updated 15 s ago" (or "unknown").
2. Select the parking → schematic with colored spaces and "Route to the nearest free space".
3. Free spaces → route to the nearest one. No free spaces → "no free spaces".
4. Drive and park → the camera marks the space occupied; if the target is taken on the way, the route switches.
5. Entry → plate read and entry time recorded (or check-in in the app).
6. Parking → the app shows how long the car has been parked.
7. Exit → plate read, time and amount calculated: "2 h 10 min, 1 000 ₸".
8. Payment through the provider (test mode).
9. Exit allowed → the barrier screen shows "open".
10. Payment failed → exit not allowed, "payment failed, amount due", no second charge; the operator sees the session.

## Operator flow

1. See the parking: spaces, free/occupied counter, open sessions.
2. Close a space with a reason (snow, repair) and correct camera errors.
3. Resolve sessions without a recognized plate or without payment.
4. Review the audit log and the data quality report: share of "unknown", corrections, failed recognitions.

```
Driver app            Platform                       Site
   |   map, schematic    |   space states + freshness   |  space camera
   |<--------------------|<-----------------------------|  (edge device, CNN)
   |                     |   plate in / out             |  entry/exit cameras
   |   session, amount   |<-----------------------------|  (or check-in in app)
   |<--------------------|                              |
   |   pay (test mode)   |---- payment provider ---->   |
   |-------------------->|<--- webhook: paid ------     |
   |   "exit allowed"    |   barrier "open" ----------->| operator screen
   |<--------------------|                              |
```

## Space states

| State | Meaning |
|---|---|
| Free | The latest valid observation shows the space empty and usable |
| Occupied | The latest valid observation shows a vehicle |
| Temporarily unavailable | Closed by the operator (snow, repair), with a reason |
| Unknown | No valid observation in the last 30 s, or the camera cannot see the space |

Every state shows its **source** (camera, operator, system) and **time**. The last known value is never shown as current.

## Architecture

```
┌──────────────────┐   ┌──────────────────┐
│ Driver app       │   │ Operator panel   │
│ (2GIS map)       │   │ (web) + barrier  │
└────────┬─────────┘   └────────┬─────────┘
         │   HTTPS REST + WSS   │
         └──────────┬───────────┘
            ┌───────▼────────┐
            │  Backend       │── payment provider (test mode)
            │  (Kazakhstan)  │── SMS gateway
            └───┬────────┬───┘
                │        │
        ┌───────▼──┐  ┌──▼──────────────────────┐
        │PostgreSQL│  │ Edge device at the site │
        │          │  │ CNN occupancy, plate    │
        └──────────┘  │ reader, offline outbox  │
                      └─────────────────────────┘
```

**Backend modules:** ingest, status engine (freshness), realtime hub, auth (operators; drivers by phone + SMS), closures, corrections, sessions, tariffs, payments, barrier adapter, audit, reports, layout and devices.

Details: [`docs/06-architecture/architecture.md`](docs/06-architecture/architecture.md).

## Competitors

| | Free-space search | Freshness / unknown | Route to a space | Payment and barrier |
|---|---|---|---|---|
| 2GIS / Yandex Maps | Parking locations | No | To the parking | No |
| UIMS Parking | Free-space count | Not stated | No | Payment |
| Parqour | No | — | No | Yes; ratings 2.2 Google Play, 3.7 App Store |
| **Turaq (this project)** | Yes | **Yes** | **Yes, with re-routing** | Yes (test mode, simulated barrier) |

Details: [`docs/03-systems_comparison/systems_comparison.md`](docs/03-systems_comparison/systems_comparison.md).

## Pilot metrics

| Group | Metric |
|---|---|
| Main (thesis) | Useless trips compared with a baseline period without the app |
| Convenience | Time from arrival to parking; time to leave; re-routes per trip |
| Detection | Accuracy day / night / snow, false-free rate, CNN vs. SVM |
| Data quality | Share of "unknown", corrections, failed plate recognitions |
| Payments | Failed payments, double charges (must be 0), exits without payment (must be 0) |
| Operator | Problem sessions per day and time to resolve |

Details: [`docs/08-verification_plan/vreification_plan.md`](docs/08-verification_plan/vreification_plan.md).

## Risks and open questions

- **Camera access.** Without the partner's camera there is no data. Gate cameras are optional: without them, entry is a check-in in the app.
- **Snow and night.** Accuracy may drop; the system shows "unknown" instead of guessing.
- **Plate recognition** fails with dirty plates and at night; failures go to the operator and are counted.
- **No booking.** Two drivers may be sent to the same space; the app re-routes and we measure how often.
- **Payments.** Choosing a provider with a usable test mode; no double charge by design.
- **Personal data.** Phones and plates need consent, hosting in Kazakhstan, and deletion after a set period.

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
| **Ansar** | Backend, system architecture, sessions and payments |
| **Bigali** | Frontend, machine learning |

## Working with the repository

- Pull the latest changes before starting work: `git pull`.
- Everyone works in their own branch; changes reach `main` through pull requests.
