# System Architecture

**Project:** Smart Parking Mobile App (product name Parkit): a pilot smart parking service for one parking area (15–30 spaces) of a business center in Astana.
**Author:** Ansar Keles (backend and architecture).
**Status:** draft for review. Items marked **(proposed)** are not decided yet and must be confirmed by the team before development starts.

**References:**
- Scope: `docs/01-proposal/proposal.md`, Section 8.
- Technology decisions: `docs/04-technology_comparison/technology_comparison.md`.
- Requirements: `docs/05-requirements/requirements.md`.
- Verification: `docs/08-verification_plan/vreification_plan.md`.

---

## 1. Summary
The driver opens the app and sees the parking on a 2GIS map with "free N, occupied M, updated X s ago". Inside the parking, a schematic shows every space as free, occupied, temporarily unavailable, or unknown. The app builds a route to the nearest free space and re-routes if that space is taken. On entry and exit the system records the time (by plate recognition or by a tap in the app), calculates the amount, takes payment through a provider in test mode, and allows exit on a simulated barrier. The operator closes spaces, corrects camera errors, resolves problem sessions, and reviews data quality.

**Architecture in one sentence:** an **edge device** at the site turns camera images into space states and plate reads, a **single backend application** in Kazakhstan decides what to display, runs parking sessions and payments, and a **driver app** and an **operator web panel** receive updates in real time.

**Key decisions:**

| # | Decision | Main reason |
|---|---|---|
| AD-1 | Images are processed only on an edge device at the site | Images never leave the site (FR-46, NFR-05); works when the internet is unstable (NFR-03) |
| AD-2 | One backend application split into modules (modular monolith) | A team of two cannot operate several services; pilot load is small |
| AD-3 | Freshness is enforced in three places: edge, backend, app | Stale data must never be shown as current, whichever link fails (FR-03, FR-08, FR-11) |
| AD-4 | Displayed state is computed by fixed precedence: closure → correction → fresh detection → unknown | One clear rule, easy to test and explain |
| AD-5 | REST for loading and actions, WebSocket for live changes | Changes appear without refresh within seconds (FR-09, NFR-02) |
| AD-6 | PostgreSQL with an append-only audit log | Structured data for spaces, sessions and payments; a log that cannot be changed (FR-38) |
| AD-7 | Drivers have accounts (phone + SMS code) only for sessions and payment; the map works without an account | A session must be linked to a plate and a payer; browsing needs no personal data (FR-17, FR-18) |
| AD-8 | Parking sessions are a state machine; payment uses one idempotency key per session | Exit is allowed only after a confirmed payment; no double charge (FR-24, FR-25) |
| AD-9 | Entry mode A (plate recognition) or B (in-app check-in) is a setting of the parking | The pilot works even if the partner does not allow entry and exit cameras |
| AD-10 | The barrier is a software adapter; in the pilot it only shows "open" on the operator screen | No physical integration in the pilot; a real barrier can replace the adapter later (FR-30) |
| AD-11 | Map, routing, and places (gas stations, EV chargers) come from 2GIS on the client | 2GIS has the most complete data for Astana; the backend does not store map data |

Section 9 gives each decision with its alternatives.

---

## 2. Architectural Drivers

| Driver | Source | Consequence |
|---|---|---|
| Stale data must never be shown as current | FR-03, FR-08, FR-11, FR-43, FR-44 | AD-3: three independent freshness checks |
| Status change visible within seconds | FR-09, FR-15, NFR-02 | AD-5; edge classifies at 1 frame per second (Section 10) |
| Route must never lead to an unknown or taken space | FR-13 – FR-16 | Target chosen only from fresh Free spaces; re-routing on every change of the target |
| Exit only after payment, never charged twice | FR-23 – FR-25, FR-30 | AD-8: session state machine and idempotent payments |
| Partner may or may not allow plate cameras | FR-19, FR-27 | AD-9: two entry modes |
| Camera images must not be stored or sent | FR-46, NFR-05 | AD-1: all image processing at the site |
| Unstable internet at the site | NFR-03 | Edge stores observations and gate events locally and resends them |
| Operator actions must be traceable | FR-35, FR-37, FR-38 | AD-6: append-only audit log |
| Personal data stored in Kazakhstan, card data never stored | NFR-06, NFR-07 | Server in Kazakhstan; payment on the provider's page |
| Team of two, limited time | Proposal, Section 8 | AD-2: one application, one database, Docker Compose |

---

## 3. System Context Diagram
The system is shown as one box. Everything outside it is a person or an external system.

```mermaid
flowchart TB
    DRIVER["«person»<br/><b>Driver</b><br/>Visitor or employee of the<br/>business center"]
    OPERATOR["«person»<br/><b>Parking operator</b><br/>Representative of the<br/>partner business center"]
    ADMIN["«person»<br/><b>Administrator</b><br/>Project team member"]

    SYS["<b>Smart Parking system</b><br/>Shows free spaces with data freshness,<br/>routes to the nearest free space,<br/>runs parking sessions and payment,<br/>lets the operator manage the parking"]

    CAM["«external system»<br/><b>Space camera</b><br/>Partner CCTV camera<br/>with a view of the spaces"]
    GATECAM["«external system»<br/><b>Entry and exit cameras</b><br/>Plate reading (mode A only)"]
    MAP["«external system»<br/><b>2GIS</b><br/>Map, routing, places"]
    PAY["«external system»<br/><b>Payment provider</b><br/>Test mode in the pilot"]
    SMS["«external system»<br/><b>SMS gateway</b><br/>Sign-in codes"]
    NTP["«external system»<br/><b>Time server (NTP)</b>"]

    DRIVER -->|"Sees free spaces and freshness,<br/>gets a route, enters, pays<br/>(mobile app)"| SYS
    OPERATOR -->|"Closes spaces, corrects states,<br/>resolves sessions, sees barrier,<br/>log and report (web panel)"| SYS
    ADMIN -->|"Configures layout, tariff,<br/>operators and devices"| SYS
    CAM -->|"Video stream (RTSP)"| SYS
    GATECAM -->|"Video stream (RTSP)"| SYS
    SYS -->|"Map tiles, routes,<br/>gas stations and EV chargers<br/>(from the app)"| MAP
    SYS -->|"Create payment,<br/>receive result"| PAY
    SYS -->|"Send code"| SMS
    SYS -->|"Clock sync"| NTP
```

| Element | Type | How it interacts | Data exchanged |
|---|---|---|---|
| Driver | Person | Mobile app; map without account, sessions and payment with account | Summary, space states, route, session time, amount, payment result |
| Parking operator | Person | Web panel, logged in | Spaces, closures, corrections, sessions, barrier state, audit log, quality report |
| Administrator | Person | Web panel, `admin` role | Layout, space distances, tariff, operator accounts, device tokens |
| Space camera | External system | Edge device reads its stream | Video frames, processed in memory and never stored |
| Entry and exit cameras | External system | Edge device reads their streams (mode A) | Video frames; only the plate text and time leave the device |
| 2GIS | External system | Map SDK and APIs called from the driver app | Map, route to the parking entrance, gas stations, EV chargers |
| Payment provider | External system | Backend creates a payment; provider calls back with the result | Session id, amount, payment status; no card data in our system |
| SMS gateway | External system | Backend sends a one-time code | Phone number, code |
| Time server (NTP) | External system | Edge device and server sync their clocks | Time only |

**Outside the system on purpose:** booking or reserving spaces, a physical barrier controller, real money (test mode only), push notifications (could be added later).

---

## 4. Use Case Diagram
Primary actors are on the left; secondary actors (who support a use case but do not start it) are on the right.

### 4.1 Driver

```mermaid
flowchart LR
    DRIVER["«actor»<br/>Driver"]
    MAP["«actor»<br/>2GIS<br/>(secondary)"]
    PAY["«actor»<br/>Payment provider<br/>(secondary)"]

    subgraph SYS["Smart Parking system"]
        UC01(["UC-01 View city map<br/>with parking summary"])
        UC02(["UC-02 View parking schematic<br/>with space states"])
        UC03(["UC-03 See Unknown<br/>instead of stale data"])
        UC04(["UC-04 Get route to the<br/>nearest free space"])
        UC05(["UC-05 Re-route when the<br/>target space is taken"])
        UC06(["UC-06 Sign in and<br/>add vehicle"])
        UC07(["UC-07 Check in<br/>(mode B)"])
        UC08(["UC-08 See parking time"])
        UC09(["UC-09 See amount<br/>and pay on exit"])
        UC10(["UC-10 See payment failed<br/>and amount due"])
    end

    DRIVER --- UC01
    DRIVER --- UC02
    DRIVER --- UC04
    DRIVER --- UC06
    DRIVER --- UC07
    DRIVER --- UC08
    DRIVER --- UC09
    UC03 -. "«extend»<br/>data older than 30 s" .-> UC01
    UC03 -. "«extend»<br/>data older than 30 s" .-> UC02
    UC05 -. "«extend»<br/>target not free" .-> UC04
    UC10 -. "«extend»<br/>payment declined" .-> UC09
    UC01 --- MAP
    UC04 --- MAP
    UC09 --- PAY
```

### 4.2 Operator, administrator, and system

```mermaid
flowchart LR
    OPERATOR["«actor»<br/>Parking operator"]
    ADMIN["«actor»<br/>Administrator"]
    TIMER["«actor»<br/>Timer"]
    CAM["«actor»<br/>Space camera<br/>(secondary)"]
    GATECAM["«actor»<br/>Entry/exit camera<br/>(secondary)"]

    subgraph SYS["Smart Parking system"]
        UC11(["UC-11 Log in / log out"])
        UC12(["UC-12 Monitor spaces,<br/>counter and open sessions"])
        UC13(["UC-13 Close space<br/>with reason"])
        UC14(["UC-14 Remove closure"])
        UC15(["UC-15 Correct camera state"])
        UC16(["UC-16 Resolve problem session"])
        UC17(["UC-17 See barrier state"])
        UC18(["UC-18 View audit log"])
        UC19(["UC-19 View data quality report"])
        UC20(["UC-20 Record audit entry"])

        UC21(["UC-21 Manage operators,<br/>layout, tariff, devices"])

        UC22(["UC-22 Detect space states"])
        UC23(["UC-23 Mark stale data<br/>as Unknown"])
        UC24(["UC-24 Record entry<br/>and exit by plate"])
    end

    OPERATOR --- UC11
    OPERATOR --- UC12
    OPERATOR --- UC13
    OPERATOR --- UC14
    OPERATOR --- UC15
    OPERATOR --- UC16
    OPERATOR --- UC17
    OPERATOR --- UC18
    OPERATOR --- UC19

    ADMIN --- UC11
    ADMIN --- UC21

    TIMER --- UC22
    TIMER --- UC23
    UC22 --- CAM
    UC24 --- GATECAM

    UC13 -. "«include»" .-> UC20
    UC14 -. "«include»" .-> UC20
    UC15 -. "«include»" .-> UC20
    UC16 -. "«include»" .-> UC20
    UC21 -. "«include»" .-> UC20
```

**Notes on the diagram:**
- **Login is a precondition** for every operator and administrator use case except UC-11. For the driver, sign-in (UC-06) is a precondition only for UC-07 – UC-10.
- **UC-20 Record audit entry** is included in every operator action that changes data, so the log cannot be skipped.
- **Timer** starts UC-22 and UC-23 on a schedule. UC-24 is started by a vehicle passing the gate camera (mode A); in mode B the driver's check-in (UC-07) and exit tap replace it.

### 4.3 Use case descriptions

| ID | Use case | Actor | Main flow | Alternative flow | Requirements |
|---|---|---|---|---|---|
| UC-01 | View city map with parking summary | Driver | Opens the app; sees the 2GIS map, the parking point with "free 12, occupied 8, updated 15 s ago", gas stations and EV chargers | Data older than 30 s → "unknown" (UC-03) | FR-01 – FR-04 |
| UC-02 | View parking schematic | Driver | Taps the parking; sees 15–30 spaces colored by state, with update time | Space closed → reason shown | FR-05 – FR-07, FR-09, FR-10 |
| UC-03 | See Unknown instead of stale data | Driver | Data older than 30 s → summary "unknown", affected spaces Unknown | Network lost → last data with its age (FR-11) | FR-03, FR-08, FR-11 |
| UC-04 | Get route to the nearest free space | Driver | Taps "Route to the nearest free space"; app highlights the space and builds a 2GIS route to the entrance | No free spaces → "no free spaces", no route | FR-12 – FR-14, FR-16 |
| UC-05 | Re-route when the target space is taken | Driver | Target becomes Occupied/Unavailable/Unknown → app picks the next nearest free space and tells the driver | No free space left → "no free spaces" | FR-15 |
| UC-06 | Sign in and add vehicle | Driver | Enters phone, gets SMS code, adds plate, gives consent | Wrong code: rejected; 3 wrong codes: wait 5 min | FR-17, NFR-05 |
| UC-07 | Check in (mode B) | Driver | Taps "I have entered" inside the parking; session opens | Farther than 200 m → button disabled | FR-19 |
| UC-08 | See parking time | Driver | Open session → timer since entry | — | FR-20 |
| UC-09 | See amount and pay on exit | Driver | Exit recorded → "2 h 10 min, 1 000 ₸" → pays → "exit allowed" | Payment declined → UC-10 | FR-21 – FR-23, FR-25 |
| UC-10 | See payment failed | Driver | Sees "payment failed, amount due: 1 000 ₸"; can try again with the same session; no second charge | Operator resolves (UC-16) | FR-24, FR-25 |
| UC-11 | Log in / log out | Operator, Administrator | Enters login and password | Wrong password: rejected; 15 min idle: session ends | FR-31, NFR-10 |
| UC-12 | Monitor spaces, counter and open sessions | Operator | Sees all spaces with states and freshness, free/occupied counter, list of open sessions with time | — | FR-32 |
| UC-13 | Close space with reason | Operator | Selects spaces, enters reason (snow, repair), saves | Empty reason: rejected | FR-33 |
| UC-14 | Remove closure | Operator | Removes a closure; spaces return to their detected state | — | FR-34 |
| UC-15 | Correct camera state | Operator | Sets the correct state with a reason; expires after 15 min unless removed earlier | Empty reason: rejected | FR-35 |
| UC-16 | Resolve problem session | Operator | Opens a session with no plate, failed payment, or no exit; enters plate, allows exit, or closes it, with a reason | — | FR-36, FR-37 |
| UC-17 | See barrier state | Operator | Sees "open" for an exit after a successful payment or a manual allow | — | FR-30 |
| UC-18 | View audit log | Operator | Sees who did what, when, and why; no edit or delete | — | FR-38, NFR-04 |
| UC-19 | View data quality report | Operator | Picks a period; sees Unknown share, number of corrections, failed plate recognitions | Period without data: empty report with a note | FR-39 |
| UC-20 | Record audit entry | System (included) | Saves user, time, action, before/after, reason | — | FR-38 |
| UC-21 | Manage operators, layout, tariff, devices | Administrator | Creates accounts, assigns parkings, draws space polygons and distances, sets tariff, registers edge devices | — | FR-31, FR-40, supports FR-05, FR-13, FR-41 |
| UC-22 | Detect space states | Timer, Space camera | Every second: frame → classification → smoothing → observation sent | Low confidence or lost view → Unknown | FR-41 – FR-44, FR-46 |
| UC-23 | Mark stale data as Unknown | Timer | Every second: spaces without a fresh observation → Unknown | — | FR-03, FR-08 |
| UC-24 | Record entry and exit by plate | Entry/exit camera | Vehicle passes → plate read → session opened (entry) or amount calculated (exit) | Plate not read or no open session → Needs review | FR-27 – FR-29 |

---

## 5. Component Diagram

```mermaid
flowchart LR
    CAM(["Space camera"])
    GCAM(["Entry/exit cameras"])

    subgraph EDGE["«device» Edge device (at the site)"]
        direction TB
        E1["Frame source"]
        E2["View checker"]
        E3["Space classifier<br/>small CNN"]
        E4["Smoother and<br/>confidence filter"]
        E7["Plate reader<br/>(mode A)"]
        E5[("Outbox<br/>SQLite")]
        E6["Uploader"]
        E1 --> E2 --> E3 --> E4 --> E5
        E7 --> E5
        E5 --> E6
    end

    subgraph BACKEND["«server» Backend application (Kazakhstan)"]
        direction TB
        B1["Ingest"]
        B2["Status engine<br/>+ freshness sweeper"]
        B3["Realtime hub"]
        B4["Auth and access"]
        B5["Closures"]
        B6["Corrections"]
        B10["Sessions"]
        B11["Tariffs"]
        B12["Payments"]
        B13["Barrier adapter<br/>(simulated)"]
        B7["Audit"]
        B8["Reports"]
        B9["Layout and devices"]
        B1 --> B2
        B1 --> B10
        B5 --> B2
        B6 --> B2
        B2 --> B3
        B10 --> B11
        B10 --> B12
        B12 --> B10
        B10 --> B13
        B13 --> B3
        B10 --> B3
        B5 --> B7
        B6 --> B7
        B10 --> B7
    end

    DB[("PostgreSQL")]
    MOB["«app»<br/>Driver mobile app"]
    WEB["«app»<br/>Operator web panel"]
    GIS(["2GIS"])
    PSP(["Payment provider"])
    SMS(["SMS gateway"])

    CAM -->|RTSP| E1
    GCAM -->|RTSP| E7
    E6 -->|"I1 ingest"| B1
    E6 -->|"I2 config"| B9
    BACKEND --> DB
    MOB -->|"I3 driver REST"| BACKEND
    WEB -->|"I5 operator REST"| BACKEND
    B3 -->|"I4 WebSocket"| MOB
    B3 -->|"I4 WebSocket"| WEB
    MOB -->|"map, route, places"| GIS
    B12 <-->|"I6 payments + webhook"| PSP
    B4 -->|"SMS code"| SMS
```

### 5.1 Edge device

| Component | Responsibility | Requirements |
|---|---|---|
| Frame source | Reads the space camera stream at 1 frame per second; can read a recorded video file for repeatable tests | FR-41 |
| View checker | Detects a dark frame, a covered lens, or a moved camera. Lost view → affected spaces `unknown` | FR-44 |
| Space classifier | Crops each space by its polygon and classifies it as `occupied` or `free` with a confidence value (small CNN; an SVM baseline runs offline for comparison) | FR-41, FR-47 |
| Smoother and confidence filter | Confidence below the threshold (starts at 0.85) → `unknown`. A new state is reported after 3 equal consecutive frames | FR-42, FR-43 |
| Plate reader (mode A) | Reads the entry and exit camera streams, detects a passing vehicle, reads the plate text with a confidence value. The plate image stays in memory | FR-27, FR-28, NFR-05, NFR-12 |
| Outbox | Writes every observation and gate event to a local SQLite queue before sending; deletes it after the server confirms | NFR-03 |
| Uploader | Sends a batch every second; sends the full state at least every 5 s as a heartbeat; downloads the layout | FR-09, FR-41 |

**Language (proposed):** Python with OpenCV and ONNX Runtime. Plate reader: an existing open-source ANPR model fine-tuned on Kazakhstani plates (proposed, to be compared in the technology comparison).

### 5.2 Backend

| Component | Responsibility | Owns data | Interface | Requirements |
|---|---|---|---|---|
| Ingest | Checks the device token and time, stores observations and gate events, passes them on | `observation`, `gate_event` | I1 | FR-41, FR-45, NFR-03 |
| Status engine | Computes the displayed state (Section 6) and the parking summary; sweeper runs every second | `space_state`, `state_history` | internal | FR-02, FR-03, FR-08 |
| Realtime hub | Sends a snapshot on connect, then changes: space states, summary, session updates, barrier state | — | I4 | FR-09, FR-15, FR-21, FR-23, FR-30 |
| Auth and access | Operator login and sessions (15-min idle timeout), driver sign-in by SMS code, roles, parking checks | `user_account`, `user_area`, `driver`, `vehicle` | I3, I5 | FR-17, FR-31, NFR-10 |
| Closures | Opens and removes closures; rejects an empty reason | `closure` | I5 | FR-10, FR-33, FR-34 |
| Corrections | Creates, removes, and expires corrections; keeps the detected value | `correction` | I5 | FR-35 |
| Sessions | Session state machine (Section 7): opens on entry, calculates on exit, waits for payment, allows exit, sends problem cases to review | `parking_session` | I3, I5 | FR-19 – FR-21, FR-27 – FR-29, FR-36, FR-37 |
| Tariffs | Stores tariffs; calculates the amount for a duration | `tariff` | I5 | FR-21, FR-40 |
| Payments | Creates a payment at the provider with an idempotency key, handles the webhook, retries safely | `payment` | I3, I6 | FR-22 – FR-25, NFR-07 |
| Barrier adapter | In the pilot: publishes "open" for an exit to the operator panel. Later: sends a command to a real barrier controller | `barrier_event` | I4 | FR-30 |
| Audit | Writes and reads the append-only log | `audit_log` | I5 | FR-38, NFR-04 |
| Reports | Data quality report for a period | reads `state_history`, `correction`, `gate_event`, `parking_session` | I5 | FR-39 |
| Layout and devices | Parkings, areas, spaces, polygons, distance from the entrance, map position, devices, tokens | `parking`, `area`, `space`, `device` | I2, I3, I5 | FR-01, FR-05, FR-13 |

Modules talk to each other only through their public functions, never through each other's tables.
**Language:** Go, with the standard `net/http` server and `pgx` for PostgreSQL (see AD-12 in Section 10). The code is in `backend/`.

### 5.3 Clients

**Driver mobile app** (Flutter, see AD-13)
- City map: 2GIS mobile SDK with the parking point and its summary; gas stations and EV chargers from the 2GIS places search, each with its own icon.
- Schematic: layout from the backend; states over WebSocket; applies the 30-second freshness rule itself, so it shows `unknown` even without a network (FR-11).
- Route: picks the nearest fresh Free space (Section 6.5), builds a 2GIS route to the parking entrance, and re-evaluates the target on every update.
- Session: sign-in, check-in (mode B), timer, amount, payment screen of the provider (in-app browser or SDK), result.

**Operator web panel** (proposed: React with TypeScript)
- Overview: spaces with states and freshness, free/occupied counter, open sessions, barrier screen.
- Closures, corrections, problem sessions, audit log, quality report.
- Admin screens (role `admin`): operators and assignments, layout and distances, tariff, devices.

---

## 6. Status Model

### 6.1 Displayed state of a space

```mermaid
flowchart TD
    A{Active closure<br/>for the space or area?} -->|yes| CL[Temporarily unavailable<br/>source: operator]
    A -->|no| B{Active manual<br/>correction?}
    B -->|yes| CO[Corrected state<br/>source: operator]
    B -->|no| C{Last valid observation<br/>newer than 30 s?}
    C -->|no| UN[Unknown<br/>source: system, reason: stale]
    C -->|yes| D[Detected state<br/>free / occupied / unknown<br/>source: camera]
```

1. **Closure** always wins: the operator decided the space cannot be used.
2. **Correction** overrides the camera until it is removed or expires after **15 minutes** (proposed).
3. **Detection** is used only while fresh. Older than 30 s → `unknown`.

Every displayed state carries its **source** (camera, operator, system), its **time**, and, for `unknown`, a **reason** (`stale`, `low_confidence`, `view_lost`).

### 6.2 Parking summary
`free` = number of spaces in state Free; `occupied` = number in state Occupied; `updated` = time of the newest heartbeat from the edge device. If `now − updated > 30 s`, the summary is `unknown` and no numbers are shown. Unavailable and Unknown spaces are counted in neither number.

### 6.3 Freshness enforcement (AD-3)

| Where | Rule | Protects against |
|---|---|---|
| Edge device | Low confidence or lost view → `unknown` | Bad or missing image (FR-43, FR-44) |
| Backend sweeper | Every 1 s: last valid observation older than 30 s → `unknown`, change published | Edge device or site internet down (FR-03, FR-08) |
| Mobile app | No update within 30 s → shown as `unknown` | Phone network down (FR-11) |

### 6.4 Late data and clock synchronization
Buffered observations arrive with their original times. All are stored as history, but only an observation younger than 30 s can change the displayed state. Gate events, unlike observations, are always applied with their original time, because a session needs the real entry and exit time.
Edge device and server sync with NTP. Ingest rejects data more than 2 s in the future and flags the device.

### 6.5 Choosing the route target
1. Candidates: spaces whose displayed state is Free and whose source time is younger than 30 s. Unknown spaces are never candidates (FR-16).
2. Each space has a fixed `distance_from_entrance_m` set during layout calibration. The target is the candidate with the smallest distance; ties go to the lower space number.
3. No candidates → "no free spaces", no route (FR-14).
4. The app re-runs steps 1–3 on every state update. If the target is no longer a candidate, the app switches to the new target and shows "space 7 was taken, new space: 9" (FR-15).
5. The 2GIS route always ends at the parking entrance; inside the parking, the target is shown on the schematic. The route outside does not change when only the target space changes.

Because there is no booking, two drivers may be sent to the same space. This is accepted for the pilot and measured (re-route count per trip).

---

## 7. Parking Session Model

### 7.1 Session states

```mermaid
stateDiagram-v2
    [*] --> Open: entry (plate read or check-in)
    [*] --> NeedsReview: plate not read at entry
    Open --> AwaitingPayment: exit recorded, amount calculated
    [*] --> NeedsReview: exit plate not read or not matched
    AwaitingPayment --> Paid: provider confirms
    AwaitingPayment --> PaymentFailed: provider declines
    PaymentFailed --> Paid: retry succeeds
    NeedsReview --> Open: operator enters plate (entry)
    NeedsReview --> Closed: operator enters plate (exit), the open session gets the exit
    AwaitingPayment --> Paid: operator allows exit with reason
    PaymentFailed --> Paid: operator allows exit with reason
    Open --> Closed: operator closes with reason
    AwaitingPayment --> Closed: operator closes with reason
    PaymentFailed --> Closed: operator closes with reason
    NeedsReview --> Paid: operator allows exit with reason
    NeedsReview --> Closed: operator closes with reason
    Paid --> Closed: barrier "open" shown, vehicle left
    Closed --> [*]
```

### 7.2 Rules
- A session has a fixed `tariff_id` from entry time; the amount is calculated once, at exit, by the Tariffs module (Section 3.5 of the requirements).
- In mode A, one open session per plate. In mode B, one open session per driver.
- Exit is allowed only in state **Paid** or by an operator action with a reason. Then the Barrier adapter publishes "open".
- A session open for more than 24 hours stays Open, so that the car can still leave as usual, but the operator sees it in the list as "entry without exit".
- When the operator allows exit or closes a session, an unfinished payment is cancelled, so the driver cannot pay for a settled session.
- In mode B, the exit time is the moment the driver taps "I am leaving"; the session moves to Awaiting payment immediately.

### 7.3 Payment without double charge (AD-8)
- One `payment` row per attempt, all linked to one session. The provider request carries an **idempotency key = session id + amount + attempt number**, so the same request sent twice creates one charge, and a new attempt after a failure is still possible. A unique index allows only one Pending or Succeeded attempt per session.
- The session moves to Paid only from the provider's **webhook** (signature checked), not from the app's redirect. A duplicate webhook for an already Paid session is ignored.
- A retry after a failure is allowed only if no attempt for this session is Pending or Succeeded.
- The provider runs in **test mode**: test cards, no real money (FR-22).

---

## 8. Data Model

```mermaid
erDiagram
    PARKING ||--o{ AREA : has
    AREA ||--o{ SPACE : contains
    AREA ||--o{ DEVICE : "observed by"
    PARKING ||--o{ TARIFF : has
    PARKING ||--o{ USER_AREA : "assigned to"
    USER_ACCOUNT ||--o{ USER_AREA : has
    DEVICE ||--o{ OBSERVATION : sends
    DEVICE ||--o{ GATE_EVENT : sends
    SPACE ||--o{ OBSERVATION : receives
    SPACE ||--|| SPACE_STATE : "current state"
    SPACE ||--o{ STATE_HISTORY : "displayed history"
    SPACE ||--o{ CLOSURE : "may have"
    SPACE ||--o{ CORRECTION : "may have"
    DRIVER ||--o{ VEHICLE : owns
    DRIVER ||--o{ PARKING_SESSION : has
    PARKING_SESSION ||--o{ PAYMENT : "paid by"
    PARKING_SESSION ||--o{ GATE_EVENT : "entry and exit"
    PARKING_SESSION ||--o{ BARRIER_EVENT : "exit allowed"
    TARIFF ||--o{ PARKING_SESSION : prices
    USER_ACCOUNT ||--o{ AUDIT_LOG : writes
```

| Table | Main columns | Notes |
|---|---|---|
| `parking` | id, name, lat, lon, entry_mode (`plate` / `app`), freshness_limit_s (30) | One parking in the pilot; the map supports more |
| `area` | id, parking_id, name | |
| `space` | id, area_id, label, polygon (JSON), map_x, map_y, distance_from_entrance_m | Distance is used for the route target (Section 6.5) |
| `device` | id, area_id, kind (`space` / `gate`), token_hash, last_seen_at, clock_error | |
| `observation` | id, space_id, device_id, observed_at, received_at, state, confidence, reason | Raw camera results |
| `space_state` | space_id, state, source, reason, state_time, updated_at | What the apps show now |
| `state_history` | id, space_id, state, source, reason, started_at | One row per displayed change |
| `closure` | id, area_id or space_id, reason, opened_by, opened_at, closed_by, closed_at | `reason` NOT NULL |
| `correction` | id, space_id, detected_state, corrected_state, reason, created_by, created_at, expires_at, removed_at | Keeps the detected value |
| `driver` | id, phone, consent_at, created_at | Personal data |
| `vehicle` | id, driver_id, plate | Personal data |
| `gate_event` | id, device_id, direction (`in` / `out`), plate_text, confidence, recognized (bool), occurred_at | No images; failed reads have `recognized = false` |
| `tariff` | id, parking_id, price_per_hour, rounding_grace_min, valid_from | |
| `parking_session` | id, parking_id, driver_id, plate, entry_method, entry_at, exit_at, duration_min, amount, tariff_id, state | State machine in Section 7 |
| `payment` | id, session_id, provider_payment_id, idempotency_key, amount, status, created_at, confirmed_at | Unique on `idempotency_key` |
| `barrier_event` | id, session_id, reason (`paid` / `operator`), user_id, created_at | Shown on the operator screen as "open" |
| `user_account` | id, login, password_hash, role | Roles: `operator`, `admin` |
| `user_area` | user_id, parking_id | |
| `audit_log` | id, user_id, action, target, before, after, reason, created_at | Append-only |

**Retention (proposed):** raw observations 90 days; `driver`, `vehicle`, plates in `gate_event` and `parking_session` are anonymized 90 days after the session ends (NFR-13); `audit_log`, `state_history`, `closure`, `correction` kept for the whole pilot.

---

## 9. Key Scenarios

### 9.1 A car leaves a space and the summary updates (FR-02, FR-09, NFR-02)

```mermaid
sequenceDiagram
    participant CAM as Space camera
    participant EDGE as Edge device
    participant ING as Ingest
    participant ENG as Status engine
    participant HUB as Realtime hub
    participant APP as Driver app

    CAM->>EDGE: frames at 1 fps
    EDGE->>EDGE: classify, 3 equal frames → free
    EDGE->>ING: POST /ingest (space 12: free)
    ING->>ENG: new observation
    ENG->>ENG: no closure, no correction, fresh → free
    ENG->>HUB: space 12 free, summary free 13, occupied 7
    HUB->>APP: space_state + summary
```

### 9.2 The camera stops sending (FR-03, FR-08)

```mermaid
sequenceDiagram
    participant EDGE as Edge device
    participant ENG as Status engine
    participant HUB as Realtime hub
    participant APP as Driver app

    EDGE--xENG: no observations
    loop every 1 s
        ENG->>ENG: spaces with observation older than 30 s?
    end
    ENG->>HUB: all spaces unknown, summary unknown
    HUB->>APP: summary "unknown", schematic all Unknown
    Note over APP: also switches by itself after 30 s<br/>without updates, route button disabled
```

### 9.3 Target space is taken while the driver is on the way (FR-15)

```mermaid
sequenceDiagram
    participant HUB as Realtime hub
    participant APP as Driver app
    participant GIS as 2GIS

    APP->>APP: target = space 7 (nearest free)
    APP->>GIS: route to parking entrance
    HUB->>APP: space 7 occupied
    APP->>APP: re-run target choice
    alt another free space exists
        APP->>APP: target = space 9, show "space 7 was taken"
    else no free spaces
        APP->>APP: show "no free spaces", stop route
    end
```

### 9.4 Entry, parking, exit, payment (mode A) (FR-20 – FR-23, FR-27, FR-28, FR-30)

```mermaid
sequenceDiagram
    participant GCAM as Entry/exit camera
    participant EDGE as Edge device
    participant SES as Sessions
    participant TAR as Tariffs
    participant PAYM as Payments
    participant PSP as Payment provider
    participant BAR as Barrier adapter
    participant HUB as Realtime hub
    participant APP as Driver app
    participant WEB as Operator panel

    GCAM->>EDGE: vehicle at entry
    EDGE->>SES: gate_event in, plate 777ABA01, 10:05
    SES->>SES: open session, tariff 500 ₸/h
    HUB->>APP: session open, timer starts
    Note over APP: driver parks, timer runs
    GCAM->>EDGE: vehicle at exit
    EDGE->>SES: gate_event out, plate 777ABA01, 12:15
    SES->>TAR: amount for 2 h 10 min
    TAR-->>SES: 1 000 ₸
    SES->>HUB: awaiting payment
    HUB->>APP: "2 h 10 min, 1 000 ₸"
    APP->>PAYM: pay session
    PAYM->>PSP: create payment, idempotency key
    PSP-->>APP: provider payment page (test card)
    PSP->>PAYM: webhook: succeeded
    PAYM->>SES: paid
    SES->>BAR: allow exit
    BAR->>HUB: barrier open
    HUB->>WEB: "open"
    HUB->>APP: "exit allowed"
```

### 9.5 Payment fails (FR-24, FR-25, FR-36)

```mermaid
sequenceDiagram
    participant APP as Driver app
    participant PAYM as Payments
    participant PSP as Payment provider
    participant SES as Sessions
    participant HUB as Realtime hub
    participant WEB as Operator panel

    APP->>PAYM: pay session
    PAYM->>PSP: create payment, idempotency key
    PSP->>PAYM: webhook: declined
    PAYM->>SES: payment failed
    SES->>HUB: session payment failed
    HUB->>APP: "payment failed, amount due 1 000 ₸"
    HUB->>WEB: session in "needs attention" list
    Note over SES: exit not allowed, no barrier event
    APP->>PAYM: try again
    PAYM->>PAYM: no pending or succeeded attempt → new attempt
    Note over WEB: or operator allows exit / closes with reason
```

### 9.6 Plate not recognized at entry (FR-29, FR-37)

```mermaid
sequenceDiagram
    participant EDGE as Edge device
    participant SES as Sessions
    participant HUB as Realtime hub
    participant WEB as Operator panel
    participant AUD as Audit

    EDGE->>SES: gate_event in, recognized = false
    SES->>SES: session NeedsReview
    SES->>HUB: needs attention
    HUB->>WEB: "plate not recognized, 10:05"
    WEB->>SES: enter plate 482BCD02, reason "dirty plate"
    SES->>AUD: record action
    SES->>SES: session Open
```

### 9.7 The operator closes spaces for snow (FR-33, FR-38)

```mermaid
sequenceDiagram
    participant WEB as Operator panel
    participant CLO as Closures
    participant AUD as Audit
    participant ENG as Status engine
    participant HUB as Realtime hub
    participant APP as Driver app

    WEB->>CLO: POST /closures (spaces 4–5, reason "snow")
    alt reason is empty
        CLO-->>WEB: 422 reason required
    else reason given
        CLO->>AUD: record entry
        CLO->>ENG: recompute spaces 4–5
        ENG->>HUB: spaces 4–5 unavailable, summary updated
        HUB->>APP: state and reason "snow"
    end
```

---

## 10. Architecture Decisions

| ID | Decision | Alternatives considered | Why this one | Consequences |
|---|---|---|---|---|
| AD-1 | Image processing on an edge device | Cloud processing | Images stay on site; works offline | Hardware to install and update remotely |
| AD-2 | Modular monolith backend | Microservices | Two developers, one site, small load | Modules must keep clear boundaries |
| AD-3 | Freshness at edge, backend, and app | Backend only | Each link can fail separately | Same rule in three places, tested separately |
| AD-4 | Fixed precedence: closure → correction → fresh detection → unknown | Last write wins | Predictable and testable | Corrections need an expiry |
| AD-5 | REST + WebSocket | Polling | Changes within seconds, less battery | Reconnect logic and snapshot on connect |
| AD-6 | PostgreSQL, append-only audit log | MongoDB | Relations between spaces, sessions, payments; database rights protect the log | Schema migrations |
| AD-7 | Driver accounts by phone + SMS, only for sessions | No accounts; email + password | A session needs a plate and a payer; phone sign-in is common in Kazakhstan; the map stays anonymous | Personal data: consent, hosting in Kazakhstan, retention |
| AD-8 | Session state machine + idempotent payments confirmed by webhook | Mark paid on app redirect | A redirect can be lost or faked; webhook + idempotency key prevents double charge | Webhook endpoint must be public and signed |
| AD-9 | Two entry modes as a setting | Plate recognition only | The partner may not allow gate cameras; mode B still lets us test the full flow | Two code paths for entry and exit; both tested |
| AD-10 | Simulated barrier adapter | Real barrier integration | No access to the partner's barrier in the pilot | A real controller can replace the adapter without changing Sessions |
| AD-11 | 2GIS on the client for map, routing, places | Yandex Maps; own map | Best local coverage of Astana, including gas stations and EV chargers | Depends on 2GIS API keys and terms |
| AD-12 | Go for the backend | Python with FastAPI; Node.js with NestJS | Choice of the team; one small program without a runtime to install; goroutines suit many open WebSocket connections; types are checked before the start | The edge device and ML stay in Python, so the project has two server-side languages, joined only by `POST /ingest`; the API description is kept by hand and checked by a test; recorded in the technology comparison, Decision 12 |
| AD-13 | Flutter for the driver app | React Native; native Kotlin and Swift | One Dart codebase builds Android and iOS (NFR-08); the same rendering on both platforms for the space schematic; official 2GIS Flutter SDK; recommended by the supervisor | Team learns Dart; 2GIS API key needed; recorded in the technology comparison, Decision 6 |

---

## 11. Quality Attributes

### 11.1 Latency budget (NFR-02)

| Step | Expected time |
|---|---|
| Smoothing: 3 frames at 1 fps | about 2–3 s |
| Inference for 15–30 crops | under 0.3 s (to be measured) |
| Upload | under 0.3 s |
| Status engine and push | under 0.2 s |
| **Total, typical** | **about 3 s** |

If the measured median is above 3 s: 2 fps capture, a shorter smoothing window, or relaxing NFR-02.

### 11.2 Failure behaviour
The rule for every availability failure: **show `unknown`, never a wrong state**. The rule for every payment or gate failure: **never let a car out unpaid without an operator decision, never charge twice**.

| Failure | Detected by | What drivers see | What the operator sees |
|---|---|---|---|
| Space camera dark, covered, or moved | Edge view checker | Affected spaces Unknown | Reason on the live map |
| Edge device off or site internet down | Backend sweeper | Summary "unknown", spaces Unknown, no route | Device last seen time |
| Phone loses network | Mobile app | Spaces Unknown after 30 s, last update time shown | — |
| Plate not read at entry or exit | Plate reader confidence | Nothing at entry; at exit "the operator will help you" | Session in "needs attention" |
| Payment declined | Provider webhook | "Payment failed, amount due X" | Session in "needs attention" |
| Webhook delayed | Payments | "Payment is being checked" | Session awaiting payment |
| Payment provider down | Payments | "Payment unavailable, contact the operator" | Session in "needs attention" |
| Backend down | Mobile app | Unknown, "no connection" | Panel unavailable; gate events wait in the edge outbox |

### 11.3 Security and personal data
- **Edge device:** unique token per device; may call only I1 and I2.
- **Operators:** password hashes (argon2 or bcrypt); 15-minute idle timeout; every request checks `user_area`.
- **Drivers:** SMS code sign-in with rate limiting; consent at sign-up; a driver sees only their own sessions.
- **Plates:** only text is stored; plate images stay in edge memory; anonymized after 90 days (proposed).
- **Payments:** card data only on the provider's side; webhook signature checked; idempotency key unique in the database.
- **Audit:** a database trigger rejects UPDATE and DELETE on `audit_log`.
- **Transport:** HTTPS and WSS only. **Hosting:** server in Kazakhstan.

### 11.4 Testability
- The edge frame source and plate reader can play recorded video, so detection and gate scenarios repeat exactly.
- The status engine, route target choice, and tariff calculation are pure functions, unit-tested without a database.
- The payment provider's test mode and a local webhook simulator are used for success, decline, delay, and duplicate webhook tests.

---

## 12. Deployment and Operations

```mermaid
flowchart LR
    subgraph SITE[Partner site]
        CAM[Space camera] --> EDGE[Edge device<br/>Docker: edge-agent]
        GCAM[Entry/exit cameras<br/>mode A] --> EDGE
    end
    subgraph SRV[Server in Kazakhstan]
        NGINX[Nginx<br/>TLS, static panel] --> APIC[Docker: backend]
        APIC --> PG[(Docker: PostgreSQL<br/>daily backup)]
    end
    EDGE -->|HTTPS| NGINX
    PHONE[Driver phones] -->|HTTPS / WSS| NGINX
    PHONE -->|SDK| GIS[2GIS]
    BROWSER[Operator browser<br/>incl. barrier screen] -->|HTTPS / WSS| NGINX
    APIC <-->|HTTPS + webhook| PSP[Payment provider<br/>test mode]
    APIC -->|HTTPS| SMS[SMS gateway]
    TEAM[Team] -.->|VPN| EDGE
```

- One virtual server with Docker Compose: Nginx, backend, PostgreSQL. Daily database backup.
- The edge device runs one container; updates over VPN (proposed: WireGuard or Tailscale).
- The barrier screen is a full-screen page of the operator panel, shown on a monitor at the exit.
- CI (proposed: GitHub Actions) runs tests on every pull request.
- One server is a single point of failure; accepted for the pilot (NFR-11).

---

## 13. Interfaces

| ID | Interface | Between | Protocol and access |
|---|---|---|---|
| I1 | Observation and gate event ingest | Edge → Ingest | HTTPS POST, device token |
| I2 | Device configuration | Edge → Layout and devices | HTTPS GET, device token |
| I3 | Driver API | Mobile app → Backend | HTTPS REST; public for map and states, driver token for sessions and payment |
| I4 | Live updates | Realtime hub → apps | WSS; public channel for states, private channel for the driver's session, token for operators |
| I5 | Operator and admin API | Operator panel → Backend | HTTPS REST, user token |
| I6 | Payments | Backend ↔ Payment provider | HTTPS; webhook with signature |

### 13.1 I1: ingest

```json
{
  "device_id": "edge-01",
  "observations": [
    { "space_id": 12, "observed_at": "2026-11-12T08:15:02Z", "state": "occupied", "confidence": 0.97 }
  ],
  "gate_events": [
    { "direction": "out", "plate_text": "777ABA01", "confidence": 0.93, "recognized": true, "occurred_at": "2026-11-12T08:15:01Z" }
  ]
}
```

### 13.2 I3 and I5: REST endpoints

| Method and path | Access | Purpose | Use case |
|---|---|---|---|
| `GET /api/v1/parkings` | public | Points with summary | UC-01 |
| `GET /api/v1/parkings/{id}/layout`, `GET /api/v1/parkings/{id}/states` | public | Schematic and states | UC-02 |
| `POST /api/v1/auth/sms`, `POST /api/v1/auth/sms/verify` | public | Driver sign-in | UC-06 |
| `POST /api/v1/me/vehicles` | driver | Add plate | UC-06 |
| `POST /api/v1/sessions/check-in`, `POST /api/v1/sessions/{id}/check-out` | driver | Mode B entry and exit | UC-07, UC-09 |
| `GET /api/v1/me` | driver | Phone and plate | UC-06 |
| `POST /api/v1/auth/sign-out` | driver | Sign out; refused during an active session | UC-06 |
| `GET /api/v1/me/sessions/current` | driver | Timer, amount, state | UC-08, UC-09 |
| `GET /api/v1/me/sessions` | driver | Finished sessions (FR-26) | UC-08 |
| `POST /api/v1/sessions/{id}/payments` | driver | Start a payment | UC-09, UC-10 |
| `POST /api/v1/payments/webhook` | provider (signed) | Payment result | UC-09, UC-10 |
| `POST /api/v1/auth/login`, `POST /api/v1/auth/logout` | user | Operator session | UC-11 |
| `GET /api/v1/parkings/{id}/sessions?state=&problems=` | operator | Open and problem sessions | UC-12, UC-16 |
| `POST /api/v1/closures`, `DELETE /api/v1/closures/{id}` | operator | Closures | UC-13, UC-14 |
| `POST /api/v1/corrections`, `DELETE /api/v1/corrections/{id}` | operator | Corrections | UC-15 |
| `POST /api/v1/sessions/{id}/resolve` | operator | Enter plate, allow exit, or close, with reason | UC-16 |
| `GET /api/v1/parkings/{id}/closures`, `GET /api/v1/parkings/{id}/corrections` | operator | What is in force now | UC-12 |
| `GET /api/v1/parkings/{id}/barrier` | operator | Last openings of the barrier | UC-17 |
| `PUT /api/v1/parkings/{id}/tariff` | operator | Tariff for new sessions (FR-40) | UC-21 |
| `GET /api/v1/audit?parking_id=` | operator | Audit log | UC-18 |
| `GET /api/v1/reports/quality?parking_id=&from=&to=` | operator | Quality report | UC-19 |
| `PUT /api/v1/areas/{id}/spaces`, `POST /api/v1/users`, `POST /api/v1/devices` | admin | Setup | UC-21 |

### 13.3 I4: WebSocket messages

`/api/v1/parkings/{id}/live` is public. It sends the whole state on connect, on every camera update and on every change. Every update is sent even when no space changed, because the app needs the new observation time to keep the data fresh (Section 6.3). The body is the same as in `GET /api/v1/parkings/{id}/states`; `free` and `occupied` are `null` when the data is stale.

```json
{ "type": "states", "parking_id": 1, "server_time": "2026-11-12T08:15:03Z", "updated_at": "2026-11-12T08:15:02Z", "free": 12, "occupied": 8,
  "spaces": [{ "space_id": 7, "state": "occupied", "source": "camera", "reason": null, "state_time": "2026-11-12T08:15:02Z" }] }
```

`/api/v1/me/live` is private: the first message from the app is `{ "token": "..." }`. `session` is `null` when there is nothing to show.

```json
{ "type": "session", "server_time": "2026-11-12T08:15:03Z",
  "session": { "session_id": 381, "state": "awaiting_payment", "plate": "777ABA01", "entry_mode": "plate",
               "entry_at": "2026-11-12T06:05:00Z", "exit_at": "2026-11-12T08:15:00Z", "duration_min": 130, "amount": 1000,
               "tariff": { "price_per_hour": 500, "grace_minutes": 15 } } }
```

`/api/v1/parkings/{id}/operator-live` is for the operator panel and also starts with `{ "token": "..." }`. It sends all unfinished sessions on connect and on every change, and a message each time the barrier opens. It does not count as activity: when the operator's session ends after 15 idle minutes, it closes with code 4401.

```json
{ "type": "sessions", "server_time": "2026-11-12T08:15:03Z", "sessions": [{ "session_id": 382, "state": "needs_review", "problem": "plate_not_recognized", "...": "..." }] }
{ "type": "barrier", "session_id": 381, "plate": "777ABA01", "state": "open" }
```

---

## 14. Alignment Check

| Requirement group | Use cases | Components | Data | Test scenario |
|---|---|---|---|---|
| FR-01 – FR-04 Map and summary | UC-01, UC-03 | Mobile app, Status engine, 2GIS | `parking`, `space_state` | TS-01, TS-02 |
| FR-05 – FR-11 Schematic and freshness | UC-02, UC-03 | Mobile app, Status engine, Realtime hub | `space`, `space_state` | TS-01, TS-02, TS-11 |
| FR-12 – FR-16 Route and re-route | UC-04, UC-05 | Mobile app, Layout | `space.distance_from_entrance_m` | TS-14, TS-15 |
| FR-17 – FR-18 Sign-in | UC-06 | Auth and access | `driver`, `vehicle` | TS-16 |
| FR-19 – FR-21 Entry, timer, amount | UC-07 – UC-09, UC-24 | Sessions, Tariffs, Plate reader | `parking_session`, `gate_event`, `tariff` | TS-17, TS-18 |
| FR-22 – FR-25 Payment | UC-09, UC-10 | Payments | `payment` | TS-19, TS-20 |
| FR-27 – FR-30 Gates and barrier | UC-17, UC-24 | Plate reader, Sessions, Barrier adapter | `gate_event`, `barrier_event` | TS-17, TS-21 |
| FR-31 – FR-38 Operator | UC-11 – UC-18 | Auth, Closures, Corrections, Sessions, Audit | `closure`, `correction`, `audit_log` | TS-06 – TS-10, TS-21 |
| FR-39 Quality report | UC-19 | Reports | `state_history`, `correction`, `gate_event` | TS-13 |
| FR-41 – FR-47 Detection | UC-22, UC-23 | Edge pipeline | `observation` | TS-03 – TS-05, metrics |

**New test scenarios** (added to the verification plan, Section 8):
- TS-14: target space becomes occupied while driving → new target within 5 s.
- TS-15: no free spaces → "no free spaces", no route; only Unknown spaces → no route.
- TS-16: sign-in with SMS code; wrong code rejected.
- TS-17: entry and exit by plate (mode A) and by check-in (mode B); session time correct.
- TS-18: amount for 10 min, 1 h 15 min, 2 h 10 min matches the tariff.
- TS-19: successful test payment → Paid → "exit allowed" and barrier "open".
- TS-20: declined payment → "payment failed"; repeated request and duplicate webhook → one charge.
- TS-21: plate not recognized → operator enters plate or allows exit with reason → logged.

---

## 15. Architecture Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Latency above 3 s | NFR-02 not met | Measure early; 2 fps or shorter window |
| Partner does not allow gate cameras | No plate-based entry | Mode B (in-app check-in) |
| Plate recognition poor at night, in snow, or with dirty plates | Many problem sessions | Count failures in the report; operator resolves; measure NFR-12 |
| Two drivers routed to the same space | Useless trip inside the parking | Re-routing; count re-routes per trip; booking is out of scope |
| Payment provider test mode differs from production | Surprises after the pilot | Use the provider's documented sandbox; keep the provider behind the Payments module |
| Personal data (phones, plates) | Legal and trust risk | Consent, hosting in Kazakhstan, anonymization after 90 days |
| 2GIS API limits or terms | Map or route unavailable | Check terms early; the schematic works without the map |
| Hosting in Kazakhstan not confirmed | NFR-06 at risk | Decide the provider with the supervisor before deployment |

---

## 16. Open Questions
- The full-screen barrier page at the exit would ask for a login after 15 idle minutes (NFR-10). It needs its own access, for example a device token.
- Entry mode for the pilot (A or B), depending on the partner's cameras.
- Payment provider with a test mode, and its webhook format.
- SMS gateway for sign-in codes.
- Tariff and rounding rule, to be agreed with the partner.
- Plate recognition model: open-source ANPR fine-tuned on Kazakhstani plates, or the partner's existing camera software.
- Correction expiry (proposed 15 minutes) and data retention (proposed 90 days).
