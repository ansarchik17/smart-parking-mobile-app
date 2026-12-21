# System Architecture

**Project:** Smart Parking Mobile App (working name Turaq): a smart parking pilot for one parking (15–30 spaces) of a business center in Astana.
**Author:** Ansar Keles (backend and architecture).
**Status:** draft for review. Items marked **(proposed)** are not decided yet and must be confirmed by the team before development starts.

**References:**
- Scope: `docs/01-proposal/proposal.md`, Section 8.
- Technology decisions: `docs/04-technology_comparison/technology_comparison.md`.
- Requirements: `docs/05-requirements/requirements.md`.
- Verification: `docs/08-verification_plan/vreification_plan.md`.

---

## 1. Summary
The driver opens the app and sees a 2GIS map with one point, the pilot parking, and "free 12, occupied 8, updated 3 s ago". Inside, a schematic shows every space as free, occupied, temporarily unavailable or unknown, with the source and time of its last update. The app shows a route to the nearest free space and switches the target if that space is taken. The driver marks entry in the app; a driver who entered while the counter was above zero is guaranteed *a* free space (not a specific one). On exit the driver marks exit, sees the amount and pays it with a real payment through a provider. The operator closes spaces, corrects errors, reads the action log and the data quality report.

**Architecture in one sentence:** an **edge device** at the site turns the images of a camera above each space into space states and the images of the gate camera into counted crossings; a **single backend application** in Kazakhstan keeps the counter, reconciles it with the cameras every 10 seconds, runs sessions and payments; a **driver app** and an **operator web panel** receive changes in real time.

**Key decisions:**

| # | Decision | Main reason |
|---|---|---|
| AD-1 | Images are processed only on an edge device at the site | Images never leave the site (FR-38, NFR-06); works when the internet is unstable (NFR-04) |
| AD-2 | One backend application split into modules (modular monolith) | A team of two cannot operate several services; the pilot load is small |
| AD-3 | One camera above each space, read about once per second | A top-down view of one space is the simplest and most reliable classification task; no occlusion by neighbours |
| AD-4 | Freshness enforced in three places: edge, backend, app (limit 10 s) | Stale data must never look current, whichever link fails (FR-03, FR-07, FR-10) |
| AD-5 | Displayed state by fixed precedence: closure → correction → fresh detection → unknown | One clear rule, easy to test and explain |
| AD-6 | A free-space counter driven by gate crossings, reconciled with the space cameras every 10 s (tolerance 2) | The counter sees cars that have entered but not parked yet; the cameras stop the counter from drifting (FR-29 – FR-33) |
| AD-7 | Count guarantee instead of booking | A driver who entered while the counter was above 0 gets *a* space; no specific space is held, so nothing needs to be released or enforced |
| AD-8 | REST for loading and actions, WebSocket for live changes | Changes appear within seconds without refresh (FR-08, NFR-02) |
| AD-9 | PostgreSQL with an append-only action log | Structured data for spaces, counter, sessions, payments; a log that cannot be changed (FR-47, NFR-05) |
| AD-10 | Driver account = phone number only; no name, plate or trip history; a paid session is unlinked from the account | Data minimization (FR-18, NFR-06); the system does not need to know who the driver is after payment |
| AD-11 | Session state machine; real payment on the provider's page; one idempotency key per session; paid only by signed webhook | No double charge (FR-27); card data never touches the system (NFR-08) |
| AD-12 | Map and route outside the parking from 2GIS on the client; the path inside the parking on our own schematic | 2GIS has the best data for Astana; the backend stores no map data |

Section 11 gives each decision with its alternatives.

---

## 2. Architectural Drivers

| Driver | Source | Consequence |
|---|---|---|
| Stale or uncertain data must never be shown as current | FR-03, FR-07, FR-10, FR-36, FR-37 | AD-4: three freshness checks; low confidence → Unknown |
| A status change is visible within seconds | FR-08, FR-14, NFR-02 | AD-3, AD-8: 1 reading per second, smoothing over 3 readings, WebSocket |
| The route never leads to an unknown or taken space | FR-12 – FR-15 | Target chosen only from fresh Free spaces; re-evaluated on every change |
| A guaranteed driver must find a space | FR-21, FR-28, FR-31 | AD-6, AD-7: counter includes cars in transit; violations reported and measured |
| The counter must not drift | FR-32, FR-33 | AD-6: reconciliation every 10 s, discrepancies logged |
| No double charge, no card data | FR-27, NFR-08, NFR-09 | AD-11 |
| No name, plate or trip history | FR-18, NFR-06 | AD-10; gate camera counts, it does not identify |
| Camera images must not be stored or sent | FR-38 | AD-1 |
| Unstable internet at the site | NFR-04 | Edge stores readings and gate events locally and resends them |
| Operator actions must be traceable | FR-43 – FR-47 | AD-9: append-only log |
| Personal data stored in Kazakhstan | NFR-07 | Server in Kazakhstan |
| Team of two, limited time | Proposal, Section 8 | AD-2: one application, one database, Docker Compose |

---

## 3. System Context Diagram
The system is shown as one box. Everything outside it is a person or an external system.

```mermaid
flowchart TB
    DRIVER["«person»<br/><b>Driver</b><br/>Visitor or employee of the<br/>business center"]
    OPERATOR["«person»<br/><b>Parking operator</b><br/>Representative of the<br/>partner business center"]
    ADMIN["«person»<br/><b>Administrator</b><br/>Project team member"]

    SYS["<b>Smart Parking system</b><br/>Shows free spaces with source and time,<br/>keeps the free-space counter and the guarantee,<br/>routes to the nearest free space,<br/>runs entry, exit and payment"]

    CAM["«external system»<br/><b>Space cameras</b><br/>One camera above each space"]
    GATECAM["«external system»<br/><b>Gate camera</b><br/>Above the entry/exit"]
    MAP["«external system»<br/><b>2GIS</b><br/>Map and route"]
    PAY["«external system»<br/><b>Payment provider</b><br/>Real payments"]
    SMS["«external system»<br/><b>SMS gateway</b><br/>Sign-in codes"]
    NTP["«external system»<br/><b>Time server (NTP)</b>"]

    DRIVER -->|"Sees free spaces, gets a route,<br/>marks entry and exit, pays<br/>(mobile app)"| SYS
    OPERATOR -->|"Closes spaces, corrects states<br/>and the counter, reads log<br/>and report (web panel)"| SYS
    ADMIN -->|"Configures layout, cameras,<br/>tariff, operators"| SYS
    CAM -->|"Video stream (RTSP)"| SYS
    GATECAM -->|"Video stream (RTSP)"| SYS
    SYS -->|"Map tiles, route<br/>(from the app)"| MAP
    SYS -->|"Create payment,<br/>receive result"| PAY
    SYS -->|"Send code"| SMS
    SYS -->|"Clock sync"| NTP
```

| Element | Type | How it interacts | Data exchanged |
|---|---|---|---|
| Driver | Person | Mobile app; map without account, session and payment with a phone account | Summary, space states with source and time, route, guarantee status, timer, amount, payment result |
| Parking operator | Person | Web panel, logged in | Spaces, counter, reconciliation results, closures, corrections, action log, quality report |
| Administrator | Person | Web panel, `admin` role | Layout, cameras, distances, tariff, operator accounts, device tokens |
| Space cameras | External system | Edge device reads each stream | Frames, processed in memory and never stored |
| Gate camera | External system | Edge device reads the stream | Frames, processed in memory; only "crossing in/out + time" leaves the device |
| 2GIS | External system | Map SDK called from the driver app | Map, route to the parking entrance |
| Payment provider | External system | Backend creates a payment; the provider calls a signed webhook | Session id, amount, status, receipt link; no card data in our system |
| SMS gateway | External system | Backend sends a one-time code | Phone number, code |
| Time server (NTP) | External system | Edge device and server sync their clocks | Time only |

**Outside the system on purpose:** booking a specific space; license plate recognition; a barrier; storing names, plates or trip history; push notifications; more than one parking.

---

## 4. Use Case Diagram
Primary actors start a use case; secondary actors support it.

### 4.1 Driver

```mermaid
flowchart LR
    DRIVER["«actor»<br/>Driver"]
    MAP["«actor»<br/>2GIS<br/>(secondary)"]
    PAY["«actor»<br/>Payment provider<br/>(secondary)"]

    subgraph SYS["Smart Parking system"]
        UC01(["UC-01 View map<br/>with parking summary"])
        UC02(["UC-02 View schematic with<br/>states, source and time"])
        UC03(["UC-03 See Unknown<br/>instead of stale data"])
        UC04(["UC-04 Get route to the<br/>nearest free space"])
        UC05(["UC-05 Re-route when the<br/>target space is taken"])
        UC06(["UC-06 Sign in by<br/>phone and SMS code"])
        UC07(["UC-07 Mark entry and<br/>see guarantee status"])
        UC08(["UC-08 See parking<br/>time and amount"])
        UC09(["UC-09 Mark exit<br/>and pay"])
        UC10(["UC-10 See payment failed<br/>and try again"])
        UC11(["UC-11 Report: no free<br/>space found"])
    end

    DRIVER --- UC01
    DRIVER --- UC02
    DRIVER --- UC04
    DRIVER --- UC06
    DRIVER --- UC07
    DRIVER --- UC08
    DRIVER --- UC09
    DRIVER --- UC11
    UC03 -. "«extend»<br/>no update for 10 s" .-> UC01
    UC03 -. "«extend»<br/>no update for 10 s" .-> UC02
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
    GATECAM["«actor»<br/>Gate camera<br/>(secondary)"]

    subgraph SYS["Smart Parking system"]
        UC12(["UC-12 Log in / log out"])
        UC13(["UC-13 Monitor spaces,<br/>counter, reconciliation"])
        UC14(["UC-14 Close space<br/>with reason"])
        UC15(["UC-15 Reopen space"])
        UC16(["UC-16 Correct space state<br/>with reason"])
        UC17(["UC-17 Correct counter<br/>with reason"])
        UC18(["UC-18 View action log"])
        UC19(["UC-19 View data<br/>quality report"])
        UC20(["UC-20 Record log entry"])
        UC21(["UC-21 Manage operators,<br/>layout, cameras, tariff"])
        UC22(["UC-22 Detect space states"])
        UC23(["UC-23 Mark stale<br/>data Unknown"])
        UC24(["UC-24 Count gate crossing<br/>and update counter"])
        UC25(["UC-25 Reconcile counter<br/>with cameras"])
    end

    OPERATOR --- UC12
    OPERATOR --- UC13
    OPERATOR --- UC14
    OPERATOR --- UC15
    OPERATOR --- UC16
    OPERATOR --- UC17
    OPERATOR --- UC18
    OPERATOR --- UC19
    ADMIN --- UC12
    ADMIN --- UC21

    TIMER --- UC22
    TIMER --- UC23
    TIMER --- UC25
    UC22 --- CAM
    UC24 --- GATECAM

    UC14 -. "«include»" .-> UC20
    UC15 -. "«include»" .-> UC20
    UC16 -. "«include»" .-> UC20
    UC17 -. "«include»" .-> UC20
    UC21 -. "«include»" .-> UC20
    UC25 -. "«include»" .-> UC20
```

**Notes:**
- **Login** (UC-12) is a precondition for every operator and administrator use case. Driver sign-in (UC-06) is a precondition only for UC-07 – UC-11; the map, schematic and route work without it.
- **UC-20 Record log entry** is included in every operator change and in every automatic counter adjustment (UC-25), so the log cannot be skipped.
- **Timer** starts UC-22, UC-23 and UC-25. UC-24 is started by a car crossing the gate line.

### 4.3 Use case descriptions

| ID | Use case | Actor | Main flow | Alternative flow | Requirements |
|---|---|---|---|---|---|
| UC-01 | View map with parking summary | Driver | Opens the app; sees the 2GIS map with one point and "free 12, occupied 8, updated 3 s ago" | No update for 10 s → "unknown" (UC-03) | FR-01 – FR-03 |
| UC-02 | View schematic | Driver | Taps the point; sees 15–30 spaces colored by state; taps a space to see source and time | Closed space → reason shown | FR-04 – FR-06, FR-08, FR-09 |
| UC-03 | See Unknown instead of stale data | Driver | Space without a reading for 10 s → Unknown; site silent for 10 s → summary "unknown" | Phone offline → last data with its age (FR-10) | FR-03, FR-07, FR-10 |
| UC-04 | Get route to the nearest free space | Driver | Taps the button; the app highlights the nearest Free space, shows the path from the entrance and a 2GIS route to the entrance | No Free space → "no free spaces", no route | FR-11 – FR-13, FR-15 |
| UC-05 | Re-route when the target is taken | Driver | Target turns Occupied/Unavailable/Unknown → next nearest Free space, message to the driver | None left → "no free spaces" | FR-14 |
| UC-06 | Sign in | Driver | Enters phone, gets SMS code, gives consent | Wrong code rejected; 3 wrong codes → wait 5 min | FR-16, NFR-06 |
| UC-07 | Mark entry and see guarantee status | Driver | Taps "I have entered" near the parking; session opens; app shows "Space guaranteed" or "No guarantee" | Farther than 200 m → button disabled | FR-20, FR-21 |
| UC-08 | See parking time and amount | Driver | Timer and current amount by tariff | — | FR-22 |
| UC-09 | Mark exit and pay | Driver, Payment provider | Taps "I am leaving" → "2 h 10 min, 1 000 ₸" → pays on the provider's page → "Paid" + receipt | Declined → UC-10 | FR-23 – FR-25, FR-27 |
| UC-10 | See payment failed | Driver | "Payment failed, amount due 1 000 ₸"; tries again; no second charge | — | FR-26, FR-27 |
| UC-11 | Report: no free space found | Driver | Guaranteed driver taps "I could not find a free space" → guarantee violation logged, operator alerted | Not guaranteed → button hidden | FR-28 |
| UC-12 | Log in / log out | Operator, Administrator | Login and password | Wrong password rejected; 15 min idle → session ends | FR-41, NFR-12 |
| UC-13 | Monitor spaces, counter, reconciliation | Operator | Sees spaces with state, source and time; counter; camera Free count; last reconciliation; open violation reports | — | FR-42 |
| UC-14 | Close space with reason | Operator | Selects spaces, enters reason, saves; counter adjusted | Empty reason rejected | FR-43 |
| UC-15 | Reopen space | Operator | Removes a closure; space returns to its detected state | — | FR-44 |
| UC-16 | Correct space state | Operator | Sets the correct state with a reason; expires after 15 min | Empty reason rejected | FR-45 |
| UC-17 | Correct counter | Operator | Enters the right counter value with a reason | Empty reason rejected | FR-46 |
| UC-18 | View action log | Operator | Sees who/what/when/why and automatic adjustments; no edit or delete | — | FR-47, NFR-05 |
| UC-19 | View data quality report | Operator | Picks a period; sees Unknown share, corrections, discrepancies, violations, failed payments | Empty period → empty report with a note | FR-48 |
| UC-20 | Record log entry | System (included) | Saves actor, time, action, before/after, reason | — | FR-47 |
| UC-21 | Manage operators, layout, cameras, tariff | Administrator | Accounts, space layout and distances, camera-to-space mapping, gate line, tariff, device tokens | — | FR-41, FR-49 |
| UC-22 | Detect space states | Timer, Space camera | Every second: frame → CNN → confidence filter → smoothing → reading sent | Low confidence or lost view → Unknown | FR-34 – FR-38 |
| UC-23 | Mark stale data Unknown | Timer | Every second: spaces without a reading for 10 s → Unknown | — | FR-07, FR-03 |
| UC-24 | Count gate crossing | Gate camera | Car crosses the line → direction → counter ± 1; entry records `counter_before` and `guaranteed` | Car stops or reverses before the line → not counted | FR-29 – FR-31 |
| UC-25 | Reconcile counter with cameras | Timer | Every 10 s: compare counter and camera Free count; difference > 2 → counter := cameras, log | > 20% Unknown → skip and log | FR-32, FR-33 |

---

## 5. Component Diagram

```mermaid
flowchart LR
    CAM(["Space cameras<br/>(one per space)"])
    GCAM(["Gate camera"])

    subgraph EDGE["«device» Edge device (at the site)"]
        direction TB
        E1["Frame source"]
        E2["View checker"]
        E3["Space classifier<br/>small CNN"]
        E4["Confidence filter<br/>+ smoother"]
        E7["Gate counter<br/>detect + track + line"]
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
        B14["Counter<br/>+ reconciler"]
        B3["Realtime hub"]
        B4["Auth and access"]
        B5["Closures"]
        B6["Corrections"]
        B10["Sessions"]
        B11["Tariffs"]
        B12["Payments"]
        B7["Action log"]
        B8["Reports"]
        B9["Layout and devices"]
        B1 --> B2
        B1 --> B14
        B2 --> B14
        B5 --> B2
        B5 --> B14
        B6 --> B2
        B6 --> B14
        B2 --> B3
        B14 --> B3
        B14 --> B7
        B10 --> B14
        B10 --> B11
        B10 --> B12
        B12 --> B10
        B10 --> B3
        B5 --> B7
        B6 --> B7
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
    MOB -->|"map, route"| GIS
    B12 <-->|"I6 payments + webhook"| PSP
    B4 -->|"SMS code"| SMS
```

### 5.1 Edge device

| Component | Responsibility | Requirements |
|---|---|---|
| Frame source | Reads each space camera at about 1 frame per second and the gate camera at 10–15 fps; can play recorded video for repeatable tests | FR-34 |
| View checker | Detects a dark, covered, frozen or moved camera, or a missing stream; that space → `unknown` with reason `view_lost` | FR-37 |
| Space classifier | Classifies the image of one space (top-down view, fixed crop) as `occupied` or `free` with a confidence (small CNN; the SVM baseline runs offline for comparison) | FR-34, FR-39 |
| Confidence filter + smoother | Confidence below the threshold (starts at 0.85) → `unknown` (`low_confidence`). A new state is accepted after 3 equal readings | FR-35, FR-36 |
| Gate counter | Detects vehicles, tracks them across frames, and emits an event only when a track crosses the virtual line; direction from the crossing side. No plate reading; frames stay in memory | FR-29, NFR-03, NFR-06 |
| Outbox | Writes every reading and gate event to a local SQLite queue before sending; deletes it after the server confirms | NFR-04 |
| Uploader | Sends a batch every second and a heartbeat with all space states at least every 5 s; downloads the layout and camera mapping | FR-08, FR-34 |

**Language (proposed):** Python with OpenCV and ONNX Runtime. Gate counter: a small pretrained vehicle detector (proposed: YOLO-nano class) with a simple tracker (proposed: ByteTrack or SORT).

### 5.2 Backend

| Component | Responsibility | Owns data | Interface | Requirements |
|---|---|---|---|---|
| Ingest | Checks the device token and time; stores readings and gate events; passes them on | `observation`, `gate_event` | I1 | FR-34, FR-40, NFR-04 |
| Status engine | Computes the displayed state of each space (Section 6); sweeper every second | `space_state`, `state_history` | internal | FR-04 – FR-07 |
| Counter + reconciler | Applies gate events to the counter; marks entries guaranteed; reconciles every 10 s; applies operator counter corrections | `counter`, `reconciliation` | internal, I5 | FR-02, FR-21, FR-29 – FR-33, FR-46 |
| Realtime hub | Snapshot on connect, then changes: space states, summary, session updates | — | I4 | FR-08, FR-14, FR-25 |
| Auth and access | Operator login (15-min idle timeout), driver SMS sign-in, roles, parking checks, account deletion | `user_account`, `user_parking`, `driver_account` | I3, I5 | FR-16, FR-19, FR-41, NFR-12 |
| Closures | Opens and removes closures; rejects an empty reason; tells the counter | `closure` | I5 | FR-09, FR-43, FR-44 |
| Corrections | Space-state corrections (with expiry) and counter corrections; keeps the detected value | `correction` | I5 | FR-45, FR-46 |
| Sessions | Session state machine (Section 8); links an entry mark to a gate event; guarantee status; violation reports; unlinks paid sessions | `parking_session`, `guarantee_report` | I3, I5 | FR-20 – FR-23, FR-28 |
| Tariffs | Tariff storage and amount calculation | `tariff` | I5 | FR-23, FR-49 |
| Payments | Creates a payment with an idempotency key, handles the signed webhook, retries safely | `payment` | I3, I6 | FR-24 – FR-27, NFR-08, NFR-09 |
| Action log | Writes and reads the append-only log | `action_log` | I5 | FR-47, NFR-05 |
| Reports | Data quality report for a period | reads history, corrections, reconciliation, reports, payments | I5 | FR-48 |
| Layout and devices | Parking, spaces, distances, camera-to-space mapping, gate line, devices, tokens | `parking`, `space`, `camera`, `device` | I2, I3, I5 | FR-01, FR-04, FR-12 |

Modules talk to each other only through their public functions, never through each other's tables.
**Framework (proposed):** Python with FastAPI (AD-13 in Section 11).

### 5.3 Clients

**Driver mobile app** (React Native or Flutter, decided by the team)
- Map: 2GIS mobile SDK with one point and its summary.
- Schematic: layout from the backend; states over WebSocket; tap a space for source and time; applies the 10-second freshness rule itself (FR-10).
- Route: picks the nearest fresh Free space (Section 6.4), shows the path on the schematic, and a 2GIS route to the entrance.
- Session: sign-in, "I have entered", guarantee status, timer, "I am leaving", amount, provider payment page, receipt, "I could not find a free space".

**Operator web panel** (proposed: React with TypeScript)
- Overview: spaces with state, source and time; counter vs. camera Free count; last reconciliation; violation reports.
- Closures, corrections (space and counter), action log, quality report.
- Admin screens (role `admin`): operators, layout and distances, cameras, gate line, tariff, devices.

---

## 6. Status Model

### 6.1 Displayed state of a space

```mermaid
flowchart TD
    A{Active closure<br/>for the space?} -->|yes| CL[Temporarily unavailable<br/>source: operator]
    A -->|no| B{Active manual<br/>correction?}
    B -->|yes| CO[Corrected state<br/>source: operator]
    B -->|no| C{Last valid reading<br/>newer than 10 s?}
    C -->|no| UN[Unknown<br/>source: system, reason: stale]
    C -->|yes| D[Detected state<br/>free / occupied / unknown<br/>source: camera]
```

1. **Closure** always wins: the operator decided the space cannot be used.
2. **Correction** overrides the camera until it is removed or expires after **15 minutes** (proposed).
3. **Detection** is used only while fresh: older than 10 s → `unknown`.

Every displayed state carries its **source** (camera with its id, operator, system), its **time**, and, for `unknown`, a **reason** (`stale`, `low_confidence`, `view_lost`).

### 6.2 Freshness enforcement (AD-4)

| Where | Rule | Protects against |
|---|---|---|
| Edge device | Low confidence or lost view → `unknown` | Bad or missing image (FR-36, FR-37) |
| Backend sweeper | Every 1 s: last reading older than 10 s → `unknown`; no heartbeat for 10 s → summary `unknown` | Edge device or site internet down (FR-03, FR-07) |
| Mobile app | No update within 10 s → shown as `unknown` | Phone network down (FR-10) |

### 6.3 Late data and clocks
Buffered readings arrive with their original times. All are stored as history, but only a reading younger than 10 s can change the displayed state. Gate events are always applied to the counter, because a car that crossed the line is in the parking whenever the event arrives; the next reconciliation corrects any error this causes. Edge device and server sync with NTP; ingest rejects data more than 2 s in the future and flags the device.

### 6.4 Choosing the route target
1. Candidates: spaces whose displayed state is Free and whose time is younger than 10 s. Unknown spaces are never candidates (FR-15).
2. Each space has a fixed `distance_from_entrance_m` from the layout. The target is the candidate with the smallest distance; ties go to the lower space number.
3. No candidates → "no free spaces", no route (FR-13).
4. The app re-runs steps 1–3 on every update. If the target is no longer a candidate, it switches and shows "space 7 was taken, new space: 9" (FR-14).
5. The 2GIS route ends at the parking entrance; inside, the path to the target is drawn on the schematic.

Two drivers may be sent to the same space: the target is a suggestion, not a reservation. Re-routes per trip are measured.

---

## 7. Counter, Guarantee and Reconciliation

### 7.1 Counter rules (AD-6)
- `open_spaces` = all spaces − closed spaces.
- Start: `counter` = number of spaces shown Free by the cameras.
- Gate event `in`: `counter_before` is stored with the event; `guaranteed = counter_before > 0`; `counter = max(counter − 1, 0)`.
- Gate event `out`: `counter = min(counter + 1, open_spaces)`.
- Closure of a Free space: `counter − 1`; reopening: the space returns to its detected state and the counter follows at the next reconciliation (proposed).
- Operator correction: `counter = value`, with a reason (FR-46).
- Summary for the map: `free = counter`, `occupied = open_spaces − counter`, `updated` = time of the last counter change or heartbeat.

### 7.2 Count guarantee (AD-7)
- An entry is **guaranteed** when the counter was above 0 just before the car crossed the entry line.
- The guarantee is about the **number** of spaces. No space is assigned to the driver and nothing is held; the app only suggests the nearest Free space.
- The driver's entry mark in the app is linked to the gate event: the most recent unlinked `in` event within 120 s before or 30 s after the mark (proposed). Its `guaranteed` value is shown in the app. If no gate event matches (gate camera down), the counter at the moment of the mark is used and the session is flagged `gate_unmatched`.
- If a guaranteed driver cannot find a space, they tap "I could not find a free space": a `guarantee_report` is stored, the operator sees it immediately, and it is counted as a **guarantee violation** in the report.

### 7.3 Reconciliation every 10 seconds

```mermaid
flowchart TD
    T[Every 10 s] --> U{Unknown spaces<br/>more than 20% of open?}
    U -->|yes| SK[Skip; log 'skipped: too many unknown']
    U -->|no| D["diff = counter − camera Free count"]
    D --> X{"|diff| > 2?"}
    X -->|no| OK[Keep counter; store result]
    X -->|yes| ADJ[counter := camera Free count<br/>log both values and diff]
```

- A difference of up to 2 is expected: cars between the gate and a space are already subtracted from the counter but still look free to the cameras.
- Every run is stored in `reconciliation` (counter, camera count, diff, action). Adjustments are also written to the action log with actor `system`.
- The quality report shows the number and size of adjustments, so a drifting gate counter or a bad space camera becomes visible.

### 7.4 Why the counter and the cameras are both needed
| | Counter (gate camera) | Space cameras |
|---|---|---|
| Sees cars still driving to a space | Yes | No |
| Errors accumulate over time | Yes (a missed crossing stays) | No |
| Tells which space is free | No | Yes |
| Used for | Summary, guarantee | Schematic, route, reconciliation |

---

## 8. Parking Session and Payment

### 8.1 Session states

```mermaid
stateDiagram-v2
    [*] --> Open: driver taps "I have entered"
    Open --> AwaitingPayment: driver taps "I am leaving", amount calculated
    Open --> Expired: no exit mark for 24 h
    AwaitingPayment --> Paid: provider webhook: succeeded
    AwaitingPayment --> PaymentFailed: provider webhook: declined
    PaymentFailed --> Paid: retry succeeds
    Paid --> [*]: unlinked from the account
    Expired --> [*]
```

### 8.2 Rules
- One open session per account.
- The session keeps `tariff_id` from entry; the amount is calculated once, at the exit mark, by the Tariffs module (requirements, Section 3.6).
- A zero amount (stay ≤ 15 min) goes straight to Paid without a payment.
- After Paid, `driver_account_id` is set to NULL: the session remains only as an anonymous accounting record. The account therefore never has a trip history (FR-18).

### 8.3 Real payment without double charge (AD-11)
- The payment is real: the merchant is the partner business center; money goes to its account at the provider. During development and automated tests the provider's sandbox is used.
- One `payment` row per attempt. The provider request carries an **idempotency key = session id + attempt number**; a new attempt is allowed only if no attempt for the session is Pending or Succeeded.
- The session becomes Paid only from the provider's **signed webhook**, never from the app's redirect. A duplicate webhook for a Paid session is ignored.
- The driver enters the card on the provider's page (or uses the provider's wallet methods); the system sees only status, amount, provider payment id and the receipt link (NFR-08).

---

## 9. Data Model

```mermaid
erDiagram
    PARKING ||--o{ SPACE : contains
    PARKING ||--o{ CAMERA : has
    PARKING ||--|| COUNTER : keeps
    PARKING ||--o{ TARIFF : has
    PARKING ||--o{ USER_PARKING : "assigned to"
    USER_ACCOUNT ||--o{ USER_PARKING : has
    DEVICE ||--o{ CAMERA : reads
    SPACE ||--o| CAMERA : "observed by"
    CAMERA ||--o{ OBSERVATION : produces
    CAMERA ||--o{ GATE_EVENT : produces
    SPACE ||--|| SPACE_STATE : "current state"
    SPACE ||--o{ STATE_HISTORY : history
    SPACE ||--o{ CLOSURE : "may have"
    SPACE ||--o{ CORRECTION : "may have"
    PARKING ||--o{ RECONCILIATION : "runs"
    DRIVER_ACCOUNT ||--o| PARKING_SESSION : "current session"
    GATE_EVENT ||--o| PARKING_SESSION : "linked entry"
    PARKING_SESSION ||--o{ PAYMENT : "paid by"
    PARKING_SESSION ||--o{ GUARANTEE_REPORT : "may have"
    TARIFF ||--o{ PARKING_SESSION : prices
    USER_ACCOUNT ||--o{ ACTION_LOG : writes
```

| Table | Main columns | Notes |
|---|---|---|
| `parking` | id, name, lat, lon, freshness_limit_s (10), reconcile_period_s (10), reconcile_tolerance (2) | One parking in the pilot |
| `space` | id, parking_id, label, map_x, map_y, distance_from_entrance_m | |
| `camera` | id, parking_id, device_id, kind (`space` / `gate`), space_id (for `space`), gate_line (JSON, for `gate`) | One camera per space |
| `device` | id, parking_id, token_hash, last_seen_at, clock_error | Edge device |
| `observation` | id, camera_id, space_id, observed_at, received_at, state, confidence, reason | Raw readings (kept 30 days, proposed) |
| `space_state` | space_id, state, source, source_id, reason, state_time, updated_at | What the apps show now |
| `state_history` | id, space_id, state, source, reason, started_at | One row per displayed change |
| `gate_event` | id, camera_id, direction (`in` / `out`), occurred_at, counter_before, counter_after, guaranteed | No images, no plates |
| `counter` | parking_id, value, open_spaces, updated_at | Current value |
| `reconciliation` | id, parking_id, run_at, counter_value, camera_free, unknown_count, diff, action (`kept` / `adjusted` / `skipped`) | Every run |
| `closure` | id, space_id, reason, opened_by, opened_at, closed_by, closed_at | `reason` NOT NULL |
| `correction` | id, target (`space` / `counter`), space_id, detected_value, corrected_value, reason, created_by, created_at, expires_at, removed_at | Keeps the detected value |
| `driver_account` | id, phone, consent_at, created_at | The only personal data. No name, no plate |
| `parking_session` | id, parking_id, driver_account_id (NULL after payment), gate_event_id, guaranteed, gate_unmatched, entry_at, exit_at, duration_min, amount, tariff_id, state | Anonymous after payment |
| `payment` | id, session_id, provider_payment_id, idempotency_key, amount, status, receipt_url, created_at, confirmed_at | Unique on `idempotency_key`; no card data |
| `guarantee_report` | id, session_id, created_at, counter_at_report, camera_free_at_report | Guarantee violations |
| `tariff` | id, parking_id, price_per_hour, free_minutes, rounding_grace_min, valid_from | |
| `user_account` | id, login, password_hash, role | Roles: `operator`, `admin` |
| `user_parking` | user_id, parking_id | |
| `action_log` | id, actor (user id or `system`), action, target, before, after, reason, created_at | Append-only |

**Retention (proposed):** raw observations 30 days; `driver_account` until the driver deletes it or 12 months without use; anonymous sessions and payments as required for accounting; `action_log`, `state_history`, `reconciliation` for the whole pilot.

---

## 10. Key Scenarios

### 10.1 A car leaves a space (FR-08, NFR-02)

```mermaid
sequenceDiagram
    participant CAM as Space camera 12
    participant EDGE as Edge device
    participant ING as Ingest
    participant ENG as Status engine
    participant HUB as Realtime hub
    participant APP as Driver app

    CAM->>EDGE: frame every ~1 s
    EDGE->>EDGE: CNN: free (0.97); 3 equal readings
    EDGE->>ING: POST /ingest (space 12: free)
    ING->>ENG: new reading
    ENG->>ENG: no closure, no correction, fresh → free
    ENG->>HUB: space 12 free, source camera C-12, 10:15:02
    HUB->>APP: space_state
```

### 10.2 A car enters: counter and guarantee (FR-21, FR-29 – FR-31)

```mermaid
sequenceDiagram
    participant GCAM as Gate camera
    participant EDGE as Edge device
    participant CNT as Counter
    participant SES as Sessions
    participant HUB as Realtime hub
    participant APP as Driver app

    GCAM->>EDGE: frames 10–15 fps
    EDGE->>EDGE: track crosses entry line, direction in
    EDGE->>CNT: gate_event in, 10:05:11
    CNT->>CNT: counter_before = 6 → guaranteed, counter = 5
    CNT->>HUB: summary free 5, occupied 15
    APP->>SES: POST /sessions/entry (10:05:20)
    SES->>SES: link to gate event 10:05:11 → guaranteed
    SES-->>APP: session open, "Space guaranteed"
```

### 10.3 Reconciliation adjusts the counter (FR-32)

```mermaid
sequenceDiagram
    participant T as Timer (10 s)
    participant CNT as Counter + reconciler
    participant ENG as Status engine
    participant LOG as Action log
    participant HUB as Realtime hub

    T->>CNT: reconcile
    CNT->>ENG: camera Free count, Unknown count
    ENG-->>CNT: free 9, unknown 1 of 20
    CNT->>CNT: counter 5, diff = −4, |diff| > 2
    CNT->>CNT: counter := 9
    CNT->>LOG: system: counter 5 → 9, cameras 9, diff −4
    CNT->>HUB: summary free 9
```

### 10.4 Target space taken on the way (FR-14)

```mermaid
sequenceDiagram
    participant HUB as Realtime hub
    participant APP as Driver app

    APP->>APP: target = space 7 (nearest free)
    HUB->>APP: space 7 occupied
    APP->>APP: re-run target choice
    alt another free space exists
        APP->>APP: target = space 9, "space 7 was taken"
    else no free spaces
        APP->>APP: "no free spaces"
    end
```

### 10.5 Exit and real payment (FR-23 – FR-27)

```mermaid
sequenceDiagram
    participant APP as Driver app
    participant SES as Sessions
    participant TAR as Tariffs
    participant PAYM as Payments
    participant PSP as Payment provider

    APP->>SES: POST /sessions/{id}/exit (12:15)
    SES->>TAR: amount for 2 h 10 min
    TAR-->>SES: 1 000 ₸
    SES-->>APP: "2 h 10 min, 1 000 ₸"
    APP->>PAYM: pay session
    PAYM->>PSP: create payment, idempotency key
    PSP-->>APP: provider payment page
    PSP->>PAYM: signed webhook: succeeded
    PAYM->>SES: paid
    SES->>SES: unlink from account
    SES-->>APP: "Paid" + receipt
    Note over PAYM: declined → "payment failed, amount due",<br/>retry with a new attempt, never two charges
```

### 10.6 The operator closes spaces for snow (FR-43, FR-47)

```mermaid
sequenceDiagram
    participant WEB as Operator panel
    participant CLO as Closures
    participant LOG as Action log
    participant ENG as Status engine
    participant CNT as Counter
    participant HUB as Realtime hub

    WEB->>CLO: POST /closures (spaces 9–10, reason "snow")
    alt reason is empty
        CLO-->>WEB: 422 reason required
    else reason given
        CLO->>LOG: record entry
        CLO->>ENG: recompute spaces 9–10
        CLO->>CNT: open spaces 18, adjust counter
        ENG->>HUB: spaces 9–10 unavailable, reason "snow"
    end
```

---

## 11. Architecture Decisions

| ID | Decision | Alternatives considered | Why this one | Consequences |
|---|---|---|---|---|
| AD-1 | Image processing on an edge device | Cloud processing | Images stay on site; works offline | Hardware to install and update remotely |
| AD-2 | Modular monolith | Microservices | Two developers, one site, small load | Modules must keep clear boundaries |
| AD-3 | One camera above each space | One CCTV camera for many spaces; ground sensors | Top-down view, no occlusion, simple model; a failed camera affects one space only | 15–30 cameras to buy, mount, power and maintain |
| AD-4 | Freshness at edge, backend and app (10 s) | Backend only | Each link can fail separately | Same rule in three places, tested separately |
| AD-5 | Fixed precedence: closure → correction → fresh detection → unknown | Last write wins | Predictable and testable | Corrections need an expiry |
| AD-6 | Gate counter reconciled with space cameras every 10 s, tolerance 2 | Cameras only; counter only | Counter covers cars in transit; cameras stop drift | Gate camera and line to calibrate; tolerance tuned in the pilot |
| AD-7 | Count guarantee, no booking | Booking a specific space; no promise at all | Gives the driver certainty without holding spaces or enforcing them | Guarantee can be broken by counter errors; violations are measured |
| AD-8 | REST + WebSocket | Polling | Changes within seconds | Reconnect logic and snapshot on connect |
| AD-9 | PostgreSQL, append-only log | MongoDB | Relations between spaces, counter, sessions, payments | Schema migrations |
| AD-10 | Phone-only account, session unlinked after payment | Accounts with name, plate and history | Minimal personal data; nothing to identify a car | No trip history for the driver; receipts come from the provider |
| AD-11 | Real payments on the provider's page, idempotency key, signed webhook | Test mode only; card form in our app | Real flow as in the idea; no card data in our system | Merchant agreement with the partner; refunds done in the provider's merchant cabinet |
| AD-12 | 2GIS on the client; path inside the parking on our schematic | Yandex Maps; own map | Best local data for Astana | Depends on 2GIS keys and terms |
| AD-13 | FastAPI (proposed) | NestJS | Same language as edge and ML | To be recorded in the technology comparison |

---

## 12. Quality Attributes

### 12.1 Latency budget (NFR-02)

| Step | Expected time |
|---|---|
| Smoothing: 3 readings at ~1 per second | about 2–3 s |
| Inference for one space image | under 0.05 s (to be measured) |
| Upload | under 0.3 s |
| Status engine and push | under 0.2 s |
| **Total, typical** | **about 3 s** |

If the measured median is above 3 s: read cameras at 2 fps, or shorten the smoothing window.

### 12.2 Failure behaviour
Rule for availability failures: **show `unknown`, never a wrong state.** Rule for payments: **never charge twice.**

| Failure | Detected by | What drivers see | What the operator sees |
|---|---|---|---|
| One space camera dark, covered, moved or offline | Edge view checker | That space Unknown | Reason on the overview |
| Edge device off or site internet down | Backend sweeper | Summary "unknown", spaces Unknown, no route | Device last seen time |
| Gate camera misses or double counts a car | Reconciliation | Counter corrected within 10 s if off by more than 2 | Adjustment in the log and the report |
| Gate camera down | No gate events + reconciliation | Counter follows the cameras; entry marks flagged `gate_unmatched` | Device status; unmatched entries in the report |
| Many spaces Unknown | Reconciler | Summary from the counter only | "Reconciliation skipped" in the log |
| Phone loses network | Mobile app | Items Unknown after 10 s, last update time | — |
| Payment declined | Provider webhook | "Payment failed, amount due X" | Failed payments in the report |
| Webhook delayed | Payments | "Payment is being checked" | — |
| Backend down | Mobile app | Unknown, "no connection" | Panel unavailable; edge events wait in the outbox |

### 12.3 Security and personal data
- **Edge device:** unique token; may call only I1 and I2.
- **Operators:** password hashes (argon2 or bcrypt); 15-minute idle timeout; every request checks `user_parking`.
- **Drivers:** SMS code with rate limiting; consent at sign-up; only the phone number is stored; account deletion in the app; a paid session is unlinked.
- **Cameras:** frames processed in memory; no images stored; the gate camera does not read plates.
- **Payments:** card data only on the provider's side; webhook signature checked; idempotency key unique in the database.
- **Log:** no UPDATE or DELETE rights on `action_log` for the application database user.
- **Transport:** HTTPS and WSS only. **Hosting:** server in Kazakhstan.

### 12.4 Testability
- Frame source and gate counter play recorded video, so detection and counting scenarios repeat exactly.
- Status engine, counter rules, reconciliation, route target choice and tariff calculation are pure functions, unit-tested without a database.
- The provider's sandbox and a local webhook simulator are used for success, decline, delay and duplicate-webhook tests; real payments are tested with small amounts before the pilot.

---

## 13. Deployment and Operations

```mermaid
flowchart LR
    subgraph SITE[Partner parking]
        CAM[Space cameras<br/>one per space, PoE] --> SW[PoE switch]
        GCAM[Gate camera] --> SW
        SW --> EDGE[Edge device<br/>Docker: edge-agent]
    end
    subgraph SRV[Server in Kazakhstan]
        NGINX[Nginx<br/>TLS, static panel] --> APIC[Docker: backend]
        APIC --> PG[(Docker: PostgreSQL<br/>daily backup)]
    end
    EDGE -->|HTTPS| NGINX
    PHONE[Driver phones] -->|HTTPS / WSS| NGINX
    PHONE -->|SDK| GIS[2GIS]
    BROWSER[Operator browser] -->|HTTPS / WSS| NGINX
    APIC <-->|HTTPS + webhook| PSP[Payment provider]
    APIC -->|HTTPS| SMS[SMS gateway]
    TEAM[Team] -.->|VPN| EDGE
```

- Space cameras and the gate camera connect to a PoE switch on the partner's network (proposed); the edge device reads all streams locally.
- One virtual server with Docker Compose: Nginx, backend, PostgreSQL. Daily database backup.
- The edge device runs one container; updates over VPN (proposed: WireGuard or Tailscale).
- CI (proposed: GitHub Actions) runs tests on every pull request.
- One server is a single point of failure; accepted for the pilot (NFR-13).

---

## 14. Interfaces

| ID | Interface | Between | Protocol and access |
|---|---|---|---|
| I1 | Readings and gate events | Edge → Ingest | HTTPS POST, device token |
| I2 | Device configuration | Edge → Layout and devices | HTTPS GET, device token |
| I3 | Driver API | Mobile app → Backend | HTTPS REST; public for map and states, driver token for sessions and payment |
| I4 | Live updates | Realtime hub → apps | WSS; public channel for states and summary, private channel for the driver's session, token for operators |
| I5 | Operator and admin API | Operator panel → Backend | HTTPS REST, user token |
| I6 | Payments | Backend ↔ Payment provider | HTTPS; webhook with signature |

### 14.1 I1: ingest

```json
{
  "device_id": "edge-01",
  "observations": [
    { "camera_id": "C-12", "space_id": 12, "observed_at": "2026-11-12T08:15:02Z", "state": "occupied", "confidence": 0.97 }
  ],
  "gate_events": [
    { "camera_id": "G-1", "direction": "in", "occurred_at": "2026-11-12T08:15:01Z" }
  ]
}
```

### 14.2 I3 and I5: REST endpoints

| Method and path | Access | Purpose | Use case |
|---|---|---|---|
| `GET /api/v1/parkings` | public | Point with summary | UC-01 |
| `GET /api/v1/parkings/{id}/layout`, `GET /api/v1/parkings/{id}/states` | public | Schematic, states with source and time | UC-02 |
| `POST /api/v1/auth/sms`, `POST /api/v1/auth/sms/verify` | public | Driver sign-in | UC-06 |
| `DELETE /api/v1/me` | driver | Delete account | FR-19 |
| `POST /api/v1/sessions/entry` | driver | Mark entry; returns guarantee status | UC-07 |
| `GET /api/v1/me/session` | driver | Timer, amount, state | UC-08 |
| `POST /api/v1/sessions/{id}/exit` | driver | Mark exit; returns amount | UC-09 |
| `POST /api/v1/sessions/{id}/payments` | driver | Start a payment | UC-09, UC-10 |
| `POST /api/v1/sessions/{id}/no-space` | driver | Report guarantee violation | UC-11 |
| `POST /api/v1/payments/webhook` | provider (signed) | Payment result | UC-09, UC-10 |
| `POST /api/v1/auth/login`, `POST /api/v1/auth/logout` | user | Operator session | UC-12 |
| `GET /api/v1/parkings/{id}/overview` | operator | Spaces, counter, camera count, last reconciliation, reports | UC-13 |
| `POST /api/v1/closures`, `DELETE /api/v1/closures/{id}` | operator | Closures | UC-14, UC-15 |
| `POST /api/v1/corrections`, `DELETE /api/v1/corrections/{id}` | operator | Space and counter corrections | UC-16, UC-17 |
| `GET /api/v1/log` | operator | Action log | UC-18 |
| `GET /api/v1/reports/quality?from=&to=` | operator | Quality report | UC-19 |
| `PUT /api/v1/parkings/{id}/tariff`, `PUT /api/v1/parkings/{id}/spaces`, `PUT /api/v1/cameras/{id}`, `POST /api/v1/users`, `POST /api/v1/devices` | admin | Setup | UC-21 |

### 14.3 I4: WebSocket messages

```json
{ "type": "summary", "parking_id": 1, "free": 12, "occupied": 8, "updated_at": "2026-11-12T08:14:47Z" }
{ "type": "space_state", "space_id": 7, "state": "occupied", "source": "camera", "source_id": "C-7", "state_time": "2026-11-12T08:15:02Z" }
{ "type": "reconciliation", "parking_id": 1, "counter": 9, "camera_free": 9, "diff": -4, "action": "adjusted" }
{ "type": "session", "session_id": 381, "state": "awaiting_payment", "duration_min": 130, "amount": 1000, "guaranteed": true }
```

---

## 15. Alignment Check

| Requirement group | Use cases | Components | Data | Test scenarios |
|---|---|---|---|---|
| FR-01 – FR-03 Map and summary | UC-01, UC-03 | Mobile app, Counter, Status engine | `counter`, `device` | TS-01, TS-02 |
| FR-04 – FR-10 Schematic and freshness | UC-02, UC-03 | Mobile app, Status engine, Realtime hub | `space_state` | TS-01 – TS-05, TS-11 |
| FR-11 – FR-15 Route | UC-04, UC-05 | Mobile app, Layout | `space.distance_from_entrance_m` | TS-14, TS-15 |
| FR-16 – FR-19 Account | UC-06 | Auth and access | `driver_account` | TS-16, TS-22 |
| FR-20 – FR-23 Entry, timer, amount | UC-07 – UC-09 | Sessions, Counter, Tariffs | `parking_session`, `gate_event`, `tariff` | TS-17, TS-18 |
| FR-24 – FR-27 Payment | UC-09, UC-10 | Payments | `payment` | TS-19, TS-20 |
| FR-28 Guarantee violation | UC-11 | Sessions, Reports | `guarantee_report` | TS-21 |
| FR-29 – FR-33 Counter and reconciliation | UC-24, UC-25 | Gate counter, Counter + reconciler | `gate_event`, `counter`, `reconciliation` | TS-12, TS-13, TS-23, TS-24 |
| FR-34 – FR-40 Detection | UC-22, UC-23 | Edge pipeline, Status engine | `observation`, `state_history` | TS-03 – TS-05, metrics |
| FR-41 – FR-49 Operator | UC-12 – UC-21 | Auth, Closures, Corrections, Action log, Reports | `closure`, `correction`, `action_log` | TS-06 – TS-10, TS-25 |

---

## 16. Architecture Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Installing 15–30 space cameras is costly or not allowed | No per-space data | Agree mounting with the partner early; start with fewer spaces (minimum 15); low-cost PoE cameras |
| Gate counting errors at night, in snow, or with two cars close together | Wrong counter, broken guarantee | Reconciliation every 10 s; measure NFR-03; tune the line and tracker on local video |
| Counter and cameras disagree often | Many adjustments, summary jumps | Report adjustments; tune tolerance; check camera calibration |
| Guaranteed driver finds no space | Trust lost | Violation report button; operator alert; measured as a key metric |
| Latency above 3 s | NFR-02 not met | 2 fps or shorter smoothing |
| Real payments need a merchant agreement | No payment in the pilot | Start the agreement early; the partner is the merchant; sandbox until then |
| Personal data (phone numbers) | Legal and trust risk | Phone only, consent, hosting in Kazakhstan, deletion on request |
| 2GIS terms | Map or route unavailable | Check early; schematic and path inside the parking work without the map |

---

## 17. Open Questions
- Space camera model, mounting and power (PoE switch) with the partner.
- Payment provider and the partner's merchant agreement; who handles refunds.
- SMS gateway for sign-in codes.
- Tariff, free minutes and rounding rule with the partner.
- Gate-event matching window (proposed 120 s / 30 s), reconciliation skip threshold (proposed 20%), correction expiry (proposed 15 min).
- Backend framework: FastAPI (proposed) or NestJS. Mobile framework: React Native or Flutter.
