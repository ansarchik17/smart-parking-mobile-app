# System Architecture

**Project:** Smart Parking Mobile App: live space availability, a route to the nearest free space, a guaranteed space on entry, and in-app payment for one pilot parking lot (15–30 spaces) of a business center in Astana.
**Author:** Ansar Keles (backend and architecture).
**Status:** draft for review. Items marked **(proposed)** are not decided yet and must be confirmed by the team before development starts.

**References:**
- Scope: `docs/01-proposal/proposal.md`, Section 8.
- Technology decisions: `docs/04-technology_comparison/technology_comparison.md`.
- Requirements: `docs/05-requirements/requirements.md`.
- Verification: `docs/08-verification_plan/vreification_plan.md`.

---

## 1. Summary
The driver sees the pilot parking on a map and opens its scheme, where every space is free, occupied, temporarily unavailable, or unknown, together with the source of the information and how fresh it is. The app draws a route to the nearest free space. The driver marks entry in the app and pays on exit through an external payment provider. A counter of free spaces, fed by the gate camera, decides whether a driver who enters is guaranteed a space; every 10 seconds it is reconciled with the space cameras. Operators close spaces, correct states and the counter, and review the action log and data quality.

**Architecture in one sentence:** an **edge device** at the site turns images from the space cameras and the gate camera into space statuses and line-crossing events, a **single backend application** in Kazakhstan keeps the displayed states, the counter, parking sessions and payments, and a **mobile app** and an **operator web panel** receive updates in real time.

**Key decisions:**

| # | Decision | Main reason |
|---|---|---|
| AD-1 | Images from all cameras are processed only on an edge device at the site | Images never leave the site (FR-36, NFR-06); works when the internet is unstable (NFR-04) |
| AD-2 | One backend application split into modules (modular monolith) | A team of two cannot operate several services; pilot load is small |
| AD-3 | Freshness is enforced in three places: edge, backend, app | Stale data must never be shown as current, whichever link fails (FR-09, FR-13) |
| AD-4 | Displayed state is computed by fixed precedence: closure → correction → fresh detection → unknown | One clear rule, easy to test and explain (FR-38, FR-40, FR-09) |
| AD-5 | REST for loading, WebSocket for live changes | Changes appear without refresh within seconds (FR-11, NFR-02) |
| AD-6 | PostgreSQL with an append-only audit log | Structured history and a log that cannot be changed (FR-42) |
| AD-7 | Driver account is a phone number only; sessions are unlinked from the account after payment | Minimal personal data (FR-01, FR-03, FR-24, NFR-06) |
| AD-8 | Two capacity sources: the gate counter for guarantees, the space cameras as reference, reconciled every 10 s | The counter reacts at the gate before the car parks; the cameras correct its drift (FR-31 – FR-34) |
| AD-9 | Payment on the provider's hosted page, confirmed by a signed server callback | Card data never enters the system (FR-21 – FR-23, NFR-08) |
| AD-10 | Route computed in the app on a lane graph that comes with the layout | Re-routing at once on a live change, no extra request (FR-14, FR-15) |

Section 11 gives each decision with its alternatives.

---

## 2. Architectural Drivers

| Driver | Source | Consequence |
|---|---|---|
| Stale data must never be shown as current | FR-09, FR-13, FR-28, FR-29 | AD-3: three independent freshness checks |
| Status change visible within seconds | FR-11, NFR-02 | AD-5; edge classifies at 1 frame per second (Section 12) |
| A driver who enters with a positive counter must find a space | FR-30 – FR-34 | AD-8: gate counter, guarantee holds, reconciliation |
| Camera images must not be stored or sent | FR-36, NFR-06 | AD-1: all image processing at the site |
| Card data must never enter the system | FR-23, NFR-08 | AD-9: hosted payment page and signed callback |
| Only the phone number may be stored for the driver | FR-01, FR-03, FR-24 | AD-7: keyed hash of the phone, sessions unlinked after payment |
| Unstable internet at the site | NFR-04 | Edge stores observations and gate events locally and resends them |
| Operator actions and counter adjustments must be traceable | FR-40 – FR-42, NFR-05 | AD-6: append-only audit log |
| Personal data stored in Kazakhstan | NFR-07 | Server hosted in Kazakhstan |
| Team of two, limited time | Proposal, Section 8 | AD-2: one application, one database, Docker Compose |

---

## 3. System Context Diagram
The system is shown as one box. Everything outside it is a person or an external system.

```mermaid
flowchart TB
    DRIVER["«person»<br/><b>Driver</b><br/>Visitor or employee of the<br/>business center"]
    OPERATOR["«person»<br/><b>Parking operator</b><br/>Representative of the<br/>partner business center"]
    ADMIN["«person»<br/><b>Administrator</b><br/>Project team member"]

    SYS["<b>Smart Parking system</b><br/>Shows the state of each space with its source<br/>and freshness, routes to the nearest free space,<br/>keeps the free-space counter and guarantees,<br/>charges for parking time"]

    SCAM["«external system»<br/><b>Space cameras</b><br/>Overhead cameras<br/>above each space"]
    GCAM["«external system»<br/><b>Gate camera</b><br/>Camera above the<br/>entry and exit line"]
    PAY["«external system»<br/><b>Payment provider</b><br/>Hosted payment page,<br/>payment callbacks"]
    SMS["«external system»<br/><b>SMS provider</b><br/>Delivers sign-in codes"]
    MAP["«external system»<br/><b>Map provider</b><br/>Map tiles for the app"]
    NTP["«external system»<br/><b>Time server (NTP)</b><br/>Reference time"]

    DRIVER -->|"Views map, scheme and route;<br/>marks entry; pays on exit<br/>(mobile app)"| SYS
    OPERATOR -->|"Closes spaces, corrects states<br/>and the counter, views log and report<br/>(web panel)"| SYS
    ADMIN -->|"Configures layout, lanes, cameras,<br/>tariff and operators<br/>(web panel)"| SYS
    SCAM -->|"Video streams,<br/>read-only"| SYS
    GCAM -->|"Video stream,<br/>read-only"| SYS
    SYS -->|"Creates payments;<br/>receives confirmations"| PAY
    SYS -->|"Sends one-time codes"| SMS
    SYS -->|"Loads map tiles"| MAP
    SYS -->|"Clock synchronization"| NTP
```

| Element | Type | How it interacts | Data exchanged |
|---|---|---|---|
| Driver | Person | Mobile app; map and scheme without sign-in, entry and payment with a phone account | Space states, counter, route, entry time, amount, payment status |
| Parking operator | Person | Web panel, logged in | Closures, corrections, audit log, history, quality report |
| Administrator | Person | Web panel, `admin` role | Layout, lane graph, camera assignment, tariff, operator accounts, device tokens |
| Space cameras | External system | Edge device reads their streams | Video frames, processed in memory and never stored |
| Gate camera | External system | Edge device reads its stream | Video frames, processed in memory and never stored |
| Payment provider | External system | Backend creates a payment; the app opens the provider's page; the provider calls the backend back | Amount, session reference, payment ID, status; no card data reaches the system |
| SMS provider | External system | Backend sends a code to a phone number | Phone number and code |
| Map provider | External system | The app loads map tiles | Map area only |
| Time server (NTP) | External system | Edge device and server sync their clocks | Time only |

**Outside the system on purpose** (proposal, Section 8): advance bookings, barriers and access control, license plate recognition, push notification services, more than one parking lot.

---

## 4. Use Case Diagram
The diagram is split in two for readability. Primary actors are on the left; secondary actors (who support a use case but do not start it) are on the right.

### 4.1 Driver

```mermaid
flowchart LR
    DRIVER["«actor»<br/>Driver"]
    SMS["«actor»<br/>SMS provider<br/>(secondary)"]
    MAP["«actor»<br/>Map provider<br/>(secondary)"]
    PAY["«actor»<br/>Payment provider<br/>(secondary)"]

    subgraph SYS["Smart Parking system"]
        UC01(["UC-01 Sign in with phone<br/>and SMS code"])
        UC02(["UC-02 View map with<br/>the pilot parking"])
        UC03(["UC-03 View parking scheme<br/>with space states"])
        UC04(["UC-04 Follow route to<br/>nearest free space"])
        UC05(["UC-05 Mark entry"])
        UC06(["UC-06 Exit and pay"])
        UC07(["UC-07 Report no free space"])
        UC08(["UC-08 Delete account"])
    end

    DRIVER --- UC01
    DRIVER --- UC02
    DRIVER --- UC03
    DRIVER --- UC04
    DRIVER --- UC05
    DRIVER --- UC06
    DRIVER --- UC08
    UC07 -. "«extend»<br/>guaranteed session,<br/>no free space found" .-> UC04
    UC01 --- SMS
    UC02 --- MAP
    UC06 --- PAY
```

### 4.2 Operator, administrator, and system

```mermaid
flowchart LR
    OPERATOR["«actor»<br/>Parking operator"]
    ADMIN["«actor»<br/>Administrator"]
    TIMER["«actor»<br/>Timer"]
    SCAM["«actor»<br/>Space cameras<br/>(secondary)"]
    GCAM["«actor»<br/>Gate camera<br/>(secondary)"]

    subgraph SYS["Smart Parking system"]
        UC09(["UC-09 Log in / log out"])
        UC10(["UC-10 Monitor states,<br/>counter and freshness"])
        UC11(["UC-11 Close space or parking"])
        UC12(["UC-12 Remove closure"])
        UC13(["UC-13 Correct space state"])
        UC14(["UC-14 Correct counter"])
        UC15(["UC-15 View action log"])
        UC16(["UC-16 View data quality report"])
        UC24(["UC-24 Record audit entry"])

        UC17(["UC-17 Manage operator accounts"])
        UC18(["UC-18 Configure layout, lanes,<br/>cameras and tariff"])
        UC19(["UC-19 Register edge device"])

        UC20(["UC-20 Detect space states"])
        UC21(["UC-21 Count gate crossings"])
        UC22(["UC-22 Mark stale data<br/>as Unknown"])
        UC23(["UC-23 Reconcile counter<br/>with cameras"])
    end

    OPERATOR --- UC09
    OPERATOR --- UC10
    OPERATOR --- UC11
    OPERATOR --- UC12
    OPERATOR --- UC13
    OPERATOR --- UC14
    OPERATOR --- UC15
    OPERATOR --- UC16

    ADMIN --- UC09
    ADMIN --- UC17
    ADMIN --- UC18
    ADMIN --- UC19

    TIMER --- UC20
    TIMER --- UC21
    TIMER --- UC22
    TIMER --- UC23
    UC20 --- SCAM
    UC21 --- GCAM

    UC11 -. "«include»" .-> UC24
    UC12 -. "«include»" .-> UC24
    UC13 -. "«include»" .-> UC24
    UC14 -. "«include»" .-> UC24
    UC17 -. "«include»" .-> UC24
    UC18 -. "«include»" .-> UC24
    UC19 -. "«include»" .-> UC24
    UC23 -. "«include»" .-> UC24
```

**Notes on the diagram:**
- **Driver sign-in is a precondition** of UC-05, UC-06, UC-07 and UC-08, not an included use case. UC-02 to UC-04 work without sign-in.
- **Operator login is a precondition** of every operator and administrator use case except UC-09.
- **UC-24 Record audit entry** is included in every use case that changes data, including the automatic counter adjustment in UC-23, so the log is written by the system and cannot be skipped.
- **Timer** is the primary actor of UC-20 to UC-23: they run continuously or on a schedule, not on a person's request. The cameras are secondary actors that supply images.

### 4.3 Use case descriptions

| ID | Use case | Actor | Main flow | Alternative flow | Requirements |
|---|---|---|---|---|---|
| UC-01 | Sign in with phone and SMS code | Driver, SMS provider | Enters phone number, gives consent, receives a code, enters it | Wrong or expired code: rejected; 5 wrong attempts: code invalidated; SMS provider down: "try later" | FR-01, FR-02, NFR-09 |
| UC-02 | View map with the pilot parking | Driver, Map provider | Opens the app; sees one marker with the free-space counter and its time | Counter unknown: marker shows "free spaces unknown" | FR-05 |
| UC-03 | View parking scheme with space states | Driver | Opens the marker; sees every space with state, source and time; changes arrive live | Data older than 10 s → *Unknown*; all *Unknown* → warning; closed space → reason shown | FR-06 – FR-13 |
| UC-04 | Follow route to nearest free space | Driver | Sees the nearest free space and the route from the entrance | Target taken: new route; no free space: message, no route | FR-14 – FR-16 |
| UC-05 | Mark entry | Driver | At the gate taps "I'm entering"; session opens; app shows entry time and the guarantee | Counter zero or unknown: entry recorded, "not guaranteed"; session already open: rejected | FR-17 – FR-19, FR-32 |
| UC-06 | Exit and pay | Driver, Payment provider | Taps "I'm leaving"; sees time and amount; pays on the provider's page; session closes on confirmation and is unlinked | Payment declined or cancelled: session stays open, retry | FR-20 – FR-24 |
| UC-07 | Report no free space | Driver | With a guaranteed session, taps "No free space found"; operator is notified | — | FR-25 |
| UC-08 | Delete account | Driver | Confirms deletion; account and phone hash removed | Open session: deletion after payment | FR-04 |
| UC-09 | Log in / log out | Operator, Administrator | Enters login and password | Wrong password: rejected; 15 min idle: session ends | FR-37, NFR-12 |
| UC-10 | Monitor states, counter and freshness | Operator | Sees all spaces with timestamps, the counter, the last reconciliation, camera health and "no free space" reports | — | FR-43 |
| UC-11 | Close space or parking | Operator | Selects spaces, enters reason, saves | Empty reason: rejected | FR-38 |
| UC-12 | Remove closure | Operator | Removes a closure; spaces return to their detected state | — | FR-39 |
| UC-13 | Correct space state | Operator | Sets the correct state with a reason; expires after 15 min unless removed earlier | Empty reason: rejected | FR-40 |
| UC-14 | Correct counter | Operator | Sets the number of occupied spaces with a reason | Empty reason: rejected | FR-41 |
| UC-15 | View action log | Operator | Sees who (or the system) changed what, when, and why; no edit or delete | — | FR-42, NFR-05 |
| UC-16 | View data quality report | Operator | Picks a period; sees the report values | Period without data: empty report with a note | FR-44 |
| UC-17 | Manage operator accounts | Administrator | Creates and disables operator accounts | — | Supports FR-37 |
| UC-18 | Configure layout, lanes, cameras and tariff | Administrator | Draws space polygons on camera images, places spaces and lanes on the scheme, sets the tariff | — | Supports FR-06, FR-14, FR-20, FR-26 |
| UC-19 | Register edge device | Administrator | Creates a device and gets its token once | — | Supports FR-26, FR-30 |
| UC-20 | Detect space states | Timer, Space cameras | Every second: frame → view check → classification → smoothing → observation | Low confidence or lost view → *Unknown* | FR-26 – FR-29, FR-36 |
| UC-21 | Count gate crossings | Timer, Gate camera | Every frame: detect and track vehicles; a full crossing of the line → event with direction | Turn-back before the line: no event; gate camera lost: counter unknown | FR-30, FR-31, FR-36 |
| UC-22 | Mark stale data as Unknown | Timer | Every second: spaces without a fresh observation → *Unknown* | — | FR-09, FR-10 |
| UC-23 | Reconcile counter with cameras | Timer | Every 10 s: compare counter with camera free count; difference > 2 → adjust and log | All spaces *Unknown*: skip and log | FR-33, FR-34 |
| UC-24 | Record audit entry | System (included) | Saves actor, time, action, before/after, reason | — | FR-42 |

UC-17 to UC-19, correction expiry and guarantee holds (Section 7.2) are not in the requirements yet, but the system cannot be set up or used safely without them and should be added to the requirements.

---

## 5. Component Diagram (draft)

```mermaid
flowchart LR
    SCAM(["Space cameras"])
    GCAM(["Gate camera"])

    subgraph EDGE["«device» Edge device (at the site)"]
        direction TB
        E1["Space frame source<br/>RTSP or video file"]
        E2["View checker"]
        E3["Space classifier<br/>small CNN"]
        E4["Smoother and<br/>confidence filter"]
        G1["Gate frame source"]
        G2["Vehicle detector<br/>and tracker"]
        G3["Line-crossing counter<br/>with direction"]
        E5[("Outbox<br/>SQLite")]
        E6["Uploader"]
        E1 --> E2 --> E3 --> E4 --> E5
        G1 --> G2 --> G3 --> E5
        E5 --> E6
    end

    subgraph BACKEND["«server» Backend application (Kazakhstan)"]
        direction TB
        B1["Ingest"]
        B2["Status engine<br/>+ freshness sweeper"]
        B10["Counter and<br/>reconciliation"]
        B11["Sessions and<br/>guarantees"]
        B12["Payments"]
        B3["Realtime hub"]
        B4["Auth and access"]
        B5["Closures"]
        B6["Corrections"]
        B7["Audit"]
        B8["Reports"]
        B9["Layout, devices<br/>and tariff"]
        B1 --> B2
        B1 --> B10
        B5 --> B2
        B6 --> B2
        B2 --> B10
        B10 --> B11
        B11 --> B12
        B2 --> B3
        B10 --> B3
        B5 --> B7
        B6 --> B7
        B10 --> B7
        B9 --> B7
        B4 --> B7
    end

    DB[("PostgreSQL")]
    PAY(["Payment provider"])
    SMS(["SMS provider"])
    MAPP(["Map provider"])

    MOB["«app»<br/>Driver mobile app"]
    WEB["«app»<br/>Operator web panel"]

    SCAM -->|RTSP| E1
    GCAM -->|RTSP| G1
    E6 -->|"I1 ingest"| B1
    E6 -->|"I2 config"| B9
    BACKEND --> DB
    MOB -->|"I3 driver REST"| BACKEND
    WEB -->|"I5 operator REST"| BACKEND
    B3 -->|"I4 WebSocket"| MOB
    B3 -->|"I4 WebSocket"| WEB
    B4 -->|"I6 send code"| SMS
    B12 -->|"I7 create payment"| PAY
    PAY -->|"I7 callback"| B12
    MOB -->|"I7 hosted page"| PAY
    MOB -->|"I8 tiles"| MAPP
```

### 5.1 Edge device

| Component | Responsibility | Requirements |
|---|---|---|
| Space frame source | Reads each space camera stream at 1 frame per second. Can read recorded video files instead, for repeatable tests. | FR-26 |
| View checker | Detects a dark frame, a covered lens, or a moved camera (brightness, sharpness, fixed landmarks on a reference image). Lost view → affected spaces `unknown`. | FR-29 |
| Space classifier | Crops each space by its polygon in its camera's frame and classifies it as `occupied` or `free` with a confidence value. | FR-26 |
| Smoother and confidence filter | Confidence below the threshold → `unknown` (starts at 0.85, tuned on the validation set). A new state is reported after 3 equal consecutive frames. | FR-27, FR-28 |
| Gate frame source | Reads the gate camera stream at the rate the tracker needs (proposed: 10 frames per second, to be measured). | FR-30 |
| Vehicle detector and tracker | Finds vehicles in the gate frame and follows each one from frame to frame. | FR-30 |
| Line-crossing counter | Emits an event only when a tracked vehicle fully crosses the line; the side it came from gives the direction (`in` or `out`). A vehicle that turns back before the line emits nothing. | FR-30 |
| Outbox | Writes every observation and gate event to a local SQLite queue before sending; deletes it after the server confirms. | NFR-04 |
| Uploader | Sends a batch every second; sends the full state of all spaces and the health of every camera at least every 5 s as a heartbeat; downloads the layout. | FR-11, FR-26, FR-31 |

Frames are processed in memory and discarded. Image saving is off by default (FR-36). License plates are not read.
**Language (proposed):** Python with OpenCV and ONNX Runtime, the same language as the ML code.

### 5.2 Backend

| Component | Responsibility | Owns data | Interface | Requirements |
|---|---|---|---|---|
| Ingest | Checks the device token and time (Section 6.4), stores observations and gate events, passes them on | `observation`, `gate_event` | I1 | FR-26, FR-30, FR-35, NFR-04 |
| Status engine | Computes the displayed state (Section 6); sweeper runs every second; records every displayed change | `space_state`, `state_history` | internal | FR-09, FR-10, FR-35 |
| Counter and reconciliation | Applies gate events and closures to the counter; marks it unknown when the gate camera is lost; reconciles with the cameras every 10 s (Section 7) | `counter`, `reconciliation` | internal | FR-31, FR-33, FR-34, FR-41 |
| Sessions and guarantees | Opens a session on the entry mark, decides the guarantee, fixes the amount on exit, unlinks the session after payment (Sections 7.2, 8) | `parking_session`, `guarantee_hold` | I3 | FR-17 – FR-20, FR-24, FR-25, FR-32 |
| Payments | Creates a payment at the provider, checks the callback signature and amount, closes the session | `payment` | I3, I7 | FR-21 – FR-23, NFR-08 |
| Realtime hub | Sends a snapshot on connect, then changes of states and the counter | — | I4 | FR-10, FR-11 |
| Auth and access | Driver sign-in by SMS code; operator login, password hashes, sessions with 15-min idle timeout, roles | `driver_account`, `sms_code`, `user_account` | I3, I5, I6 | FR-01, FR-02, FR-04, FR-37, NFR-09, NFR-12 |
| Closures | Opens and removes closures; rejects an empty reason | `closure` | I5 | FR-12, FR-38, FR-39 |
| Corrections | Creates, removes, and expires space corrections; keeps the detected value; applies counter corrections | `correction` | I5 | FR-40, FR-41 |
| Audit | Writes and reads the append-only log | `audit_log` | I5 | FR-42, NFR-05 |
| Reports | Data quality report for a period | reads `state_history`, `observation`, `correction`, `reconciliation`, `parking_session`, `audit_log` | I5 | FR-44 |
| Layout, devices and tariff | Parking, spaces, polygons, lane graph, cameras, devices, tokens, tariff | `parking`, `space`, `lane_node`, `lane_edge`, `camera`, `device`, `tariff` | I2, I3, I5 | FR-05, FR-06, FR-14, FR-20 |

Modules talk to each other only through their public functions, never through each other's tables. This keeps the monolith easy to split later if needed.
**Framework (proposed):** Python with FastAPI (see AD-11 in Section 11).

### 5.3 Clients

**Driver mobile app** (React Native or Flutter, decided by the team)
- Map, scheme and route work without sign-in; entry, exit, payment and account deletion need a phone account.
- On start: loads the parking, layout, lane graph and states over REST, then subscribes over WebSocket.
- Applies the 10-second freshness rule itself, so it shows `unknown` even without a network (FR-13).
- Shows a parking-wide warning when all spaces are `unknown` (FR-10).
- Computes the route on the lane graph and recomputes it on every state change (FR-14, FR-15).
- Opens the payment provider's page in an in-app browser; never shows its own card form (FR-23).
- Keeps the phone number only on the device; there is no trip history screen (FR-24).

**Operator web panel** (proposed: React with TypeScript)
- Operator screens: live scheme with timestamps, counter, last reconciliation and camera health; closures; corrections of spaces and the counter; action log; history; data quality report.
- Admin screens (role `admin`): operators, layout and lane calibration, cameras, devices, tariff.

---

## 6. Status Model

### 6.1 Displayed state

```mermaid
flowchart TD
    A{Active closure<br/>for the space or parking?} -->|yes| CL[Temporarily unavailable<br/>source: operator]
    A -->|no| B{Active manual<br/>correction?}
    B -->|yes| CO[Corrected state<br/>source: operator<br/>with time of correction]
    B -->|no| C{Last valid observation<br/>newer than 10 s?}
    C -->|no| UN[Unknown<br/>source: system, reason: stale]
    C -->|yes| D[Detected state<br/>free / occupied / unknown<br/>source: camera]
```

1. **Closure** always wins: the operator decided the space cannot be used.
2. **Correction** overrides the camera until it is removed or expires after **15 minutes** (proposed). A short expiry stops an old correction from looking like current data if the camera fails. The app shows when the correction was made.
3. **Detection** is used only while fresh. Older than 10 s → `unknown`.

Every displayed state carries its **source** (camera, operator, system), its **time**, and, for `unknown`, a **reason** (`stale`, `low_confidence`, `view_lost`).

### 6.2 Freshness enforcement (AD-3)

| Where | Rule | Protects against |
|---|---|---|
| Edge device | Low confidence or lost view → `unknown` | Bad or missing image (FR-28, FR-29) |
| Backend sweeper | Every 1 s: last valid observation older than 10 s → `unknown`, change published | Edge device or site internet down (FR-09) |
| Mobile app | No update for a space within 10 s → shown as `unknown` | Phone network down (FR-13) |

### 6.3 Late data after reconnection
Buffered observations arrive with their original times (NFR-04). All are stored as history, but only an observation younger than 10 s can change the displayed state. A buffered "free" from ten minutes ago is never shown as current. Buffered gate events are different: they are real crossings, so they are applied to the counter in order (Section 7.1).

### 6.4 Clock synchronization
Freshness depends on `observed_at`, set by the edge device. A device clock running ahead would make old data look fresh.
- Edge device and server sync with NTP.
- Ingest compares `observed_at` with the server's `received_at`: more than 2 s in the future → rejected and the device is flagged; older than 10 s on arrival → history only.
- A flagged device stops updating its spaces, so the sweeper turns them `unknown`, the counter becomes unknown, and the operator panel shows the fault.

---

## 7. Counter, Guarantee and Reconciliation

### 7.1 Counter
The counter keeps one row per parking: `occupied` and an `available` flag. Derived values:
- **usable** = total spaces − spaces with an active closure;
- **free** = usable − occupied, kept between 0 and usable.

| Event | Effect |
|---|---|
| Gate event `in` | `occupied` + 1 |
| Gate event `out` | `occupied` − 1 |
| Closure opened or removed | `usable` changes at once |
| Operator counter correction | `occupied` set to the given value, logged with the reason (FR-41) |
| Reconciliation adjustment | `occupied` set so that `free` equals the camera free count, logged (Section 7.3) |
| No gate camera heartbeat for 10 s | `available` = false: the app shows "free spaces unknown"; no guarantees are given |
| Buffered gate events after reconnection | Applied in order of `crossed_at`; the next reconciliation corrects what remains |

Every change of the counter is published to the apps through the Realtime hub (FR-11).

### 7.2 Guarantee
The guarantee is decided at the driver's entry mark (FR-32):
1. Entry marks are processed one at a time (a row lock on the counter).
2. **Guarantee capacity** = `free` − active holds.
3. If the counter is available and the guarantee capacity is above zero, the session is marked `guaranteed` and a **hold** is created for **2 minutes** (proposed), long enough to drive from the gate across the line.
4. Otherwise the session opens without a guarantee and the app says why.

A hold expires by time only; it is not matched to a gate event, because the gate camera cannot tell an app user's car from any other. For up to 2 minutes after a guaranteed car crosses the line it is therefore counted twice: once by the gate event and once by its hold. This errs on the side of refusing a guarantee, never on giving one without a space.

The guarantee covers the **number** of spaces. The route shows the nearest free space but does not reserve it.

**Limitation:** the pilot has no barrier. Cars without the app still enter and are counted by the gate camera, so the guarantee holds only as far as the counter is right. Failures are reported by drivers (FR-25) and measured in the pilot.

### 7.3 Reconciliation
Every 10 seconds (FR-33, FR-34):
1. **Camera free count** = number of spaces whose displayed state is `free`. Spaces in `unknown` are not counted as free, so the camera free count can only be too low, which is the safe direction for the guarantee.
2. If every space is `unknown`, the run is **skipped** and recorded.
3. **Difference** = counter `free` − camera free count.
4. If |difference| > 2, `occupied` is set so that `free` equals the camera free count; the run is recorded and an audit entry is written with actor `system`.
5. Otherwise nothing changes; the difference is still recorded for the quality report.

The tolerance of 2 spaces absorbs cars that have crossed the gate line but have not parked yet, and cars leaving a space on their way to the exit.

### 7.4 Sequence: entry mark with a guarantee

```mermaid
sequenceDiagram
    participant APP as Driver app
    participant SES as Sessions and guarantees
    participant CNT as Counter
    participant DB as PostgreSQL
    participant GATE as Edge (gate)
    participant ING as Ingest

    APP->>SES: POST /sessions (entry mark)
    SES->>CNT: lock counter, read free and holds
    alt counter available and free − holds > 0
        SES->>DB: insert session (guaranteed), insert hold (2 min)
        SES-->>APP: entered_at, guaranteed: true
    else zero or unknown
        SES->>DB: insert session (not guaranteed)
        SES-->>APP: entered_at, guaranteed: false, reason
    end
    GATE->>ING: gate event "in"
    ING->>CNT: occupied + 1
    CNT->>CNT: publish new counter
```

---

## 8. Parking Session and Payment

### 8.1 Session lifecycle

```mermaid
stateDiagram-v2
    [*] --> open: entry mark
    open --> exit_requested: "I'm leaving", amount fixed
    exit_requested --> exit_requested: payment declined or cancelled
    exit_requested --> open: amount not paid within 15 min (recalculated on next exit request)
    exit_requested --> paid: provider callback, signature and amount checked
    paid --> [*]: session unlinked from the account
```

### 8.2 Amount
- Parking time = `exit_requested_at` − `entered_at`.
- Amount = parking time at the active tariff (rate per hour and rounding rule, set by the partner and configured by the administrator).
- The amount is fixed when the driver requests exit and is valid for **15 minutes** (proposed). After that the next exit request recalculates it.
- The amount is always computed on the server; the app only displays it (NFR-08).

### 8.3 Payment flow
1. The app asks the backend to pay the session.
2. **Payments** creates a payment at the provider with the amount and the session reference and receives the URL of the provider's payment page.
3. The app opens that page in an in-app browser; the driver enters card details there (FR-23).
4. The provider sends a **callback** to the backend. Payments checks the signature, the amount and the session reference, and repeats of the same callback are ignored (idempotent by provider payment ID).
5. On success the session becomes `paid`, `account_id` is cleared, and the app is told the result.
6. The page's return to the app only shows the status; the callback is the only source of truth.

### 8.4 What is stored
- Session: entry time, exit request time, amount, guarantee flag, status. After payment the record has no link to the account (FR-24) and is kept for accounting and pilot metrics.
- Payment: provider payment ID, amount, status, times. No card number, card holder or other card data (FR-23).

---

## 9. Data Model

```mermaid
erDiagram
    PARKING ||--o{ SPACE : contains
    PARKING ||--o{ LANE_NODE : "lane graph"
    LANE_NODE ||--o{ LANE_EDGE : connects
    PARKING ||--o{ DEVICE : "observed by"
    DEVICE ||--o{ CAMERA : reads
    CAMERA ||--o{ SPACE : covers
    DEVICE ||--o{ OBSERVATION : sends
    SPACE ||--o{ OBSERVATION : receives
    DEVICE ||--o{ GATE_EVENT : sends
    SPACE ||--|| SPACE_STATE : "current state"
    SPACE ||--o{ STATE_HISTORY : "displayed history"
    PARKING ||--|| COUNTER : has
    PARKING ||--o{ RECONCILIATION : "checked by"
    PARKING ||--o{ CLOSURE : "may have"
    SPACE ||--o{ CLOSURE : "may have"
    SPACE ||--o{ CORRECTION : "may have"
    PARKING ||--o{ TARIFF : "charged by"
    DRIVER_ACCOUNT ||--o{ PARKING_SESSION : "open session only"
    PARKING_SESSION ||--o| GUARANTEE_HOLD : "may have"
    PARKING_SESSION ||--o{ PAYMENT : "paid by"
    USER_ACCOUNT ||--o{ CLOSURE : opens
    USER_ACCOUNT ||--o{ CORRECTION : creates
    USER_ACCOUNT ||--o{ AUDIT_LOG : writes
```

| Table | Main columns | Notes |
|---|---|---|
| `parking` | id, name, lat, lon, total_spaces, freshness_limit_s (10) | One parking in the pilot |
| `space` | id, parking_id, label, camera_id, polygon (JSON), map_x, map_y, lane_node_id | Polygon for the edge device, position and lane access point for the apps |
| `lane_node`, `lane_edge` | node: id, parking_id, x, y, kind (`entrance`, `junction`, `space_access`); edge: from_node, to_node, length_m, one_way | Lane graph for the route (FR-14) |
| `device` | id, parking_id, token_hash, last_seen_at, clock_error | Edge device identity and health |
| `camera` | id, device_id, kind (`space` or `gate`), name, last_ok_at | Camera health for the operator panel |
| `observation` | id, space_id, device_id, observed_at, received_at, state, confidence, reason | Raw camera results; unique on (device_id, space_id, observed_at) |
| `gate_event` | id, device_id, event_id, crossed_at, direction, confidence | Unique on (device_id, event_id), so a resend does not count twice |
| `space_state` | space_id, state, source, reason, state_time, updated_at | One row per space: what the apps show now |
| `state_history` | id, space_id, state, source, reason, started_at | One row per displayed change, including sweeper changes |
| `counter` | parking_id, occupied, available, updated_at, last_change_source | One row; free and usable are derived (Section 7.1) |
| `reconciliation` | id, parking_id, run_at, counter_free, camera_free, unknown_count, difference, action (`none`, `adjusted`, `skipped`) | One row per 10-s run (8,640 per day) |
| `closure` | id, parking_id or space_id, reason, opened_by, opened_at, closed_by, closed_at | `reason` NOT NULL |
| `correction` | id, space_id, detected_state, corrected_state, reason, created_by, created_at, expires_at, removed_at | Keeps the original detected value (FR-40) |
| `tariff` | id, parking_id, rate_per_hour, rounding_minutes, valid_from | Set by the partner |
| `driver_account` | id, phone_hash, consent_at, created_at | Phone stored only as a keyed hash; no name, no car number (FR-03) |
| `sms_code` | id, phone_hash, code_hash, expires_at, attempts | Deleted after use or expiry |
| `parking_session` | id, account_id (NULL after payment), entered_at, exit_requested_at, amount, amount_valid_until, guaranteed, status, no_space_reported_at | Unlinked after payment (FR-24) |
| `guarantee_hold` | id, session_id, created_at, expires_at | Counts against the guarantee capacity until it expires |
| `payment` | id, session_id, provider_payment_id, amount, status, created_at, confirmed_at | No card data (FR-23) |
| `user_account` | id, login, password_hash, role | Roles: `operator`, `admin` |
| `audit_log` | id, actor (user id or `system`), action, target, before, after, reason, created_at | Append-only: the application database user has INSERT and SELECT only |

**Why `state_history` is separate from `observation`:** `observation` holds only what the camera saw. When a space becomes `unknown` because nothing arrived, there is no observation, yet drivers saw `unknown`. History (FR-35) and the Unknown share in the report (FR-44) need the displayed state, not only the camera's.

**Phone number:** stored as a keyed hash (HMAC with a server secret), because a plain hash of a phone number can be reversed by trying all numbers. The number in plain form is held only in memory while the SMS is sent. The SMS provider still receives it; this is stated in the consent text.

**Volume and retention:** changes plus a heartbeat every 5 s give about 30 × 17,280 ≈ 520,000 observation rows per day, which PostgreSQL handles without special tools. Raw observations are kept for 90 days (proposed); `state_history`, `gate_event`, `reconciliation`, `closure`, `correction`, unlinked `parking_session`, `payment`, and `audit_log` are kept for the whole pilot. `sms_code` rows are deleted after use or expiry. No table stores images, license plates, names, car numbers, or card data.

---

## 10. Key Scenarios
Each sequence shows how components work together in a scenario from the verification plan.

### 10.1 A car leaves a space (TS-01, FR-11, NFR-02)

```mermaid
sequenceDiagram
    participant CAM as Space camera
    participant EDGE as Edge device
    participant ING as Ingest
    participant ENG as Status engine
    participant DB as PostgreSQL
    participant HUB as Realtime hub
    participant APP as Driver app

    CAM->>EDGE: frames at 1 fps
    EDGE->>EDGE: classify, 3 equal frames → free
    EDGE->>EDGE: write to outbox
    EDGE->>ING: POST /ingest (space 12: free)
    ING->>ING: check token and time
    ING->>DB: insert observation
    ING->>ENG: new observation
    ENG->>ENG: no closure, no correction, fresh → free
    ENG->>DB: update space_state, insert state_history
    ENG->>HUB: space 12 changed
    HUB->>APP: space 12 free, source camera, observed_at
    APP->>APP: recompute route
```

### 10.2 The space cameras stop sending (TS-02, FR-09, FR-10, FR-34)

```mermaid
sequenceDiagram
    participant EDGE as Edge device
    participant ENG as Status engine
    participant REC as Counter and reconciliation
    participant DB as PostgreSQL
    participant HUB as Realtime hub
    participant APP as Driver app

    EDGE--xENG: no observations
    loop every 1 s
        ENG->>DB: find spaces with observation older than 10 s
    end
    ENG->>DB: set unknown (reason stale), insert state_history
    ENG->>HUB: spaces changed, all unknown
    HUB->>APP: space states unknown
    HUB->>APP: parking warning, all unknown
    REC->>DB: next run: all unknown → skipped, recorded
    Note over APP: also switches to unknown by itself<br/>after 10 s without updates
```

### 10.3 Reconciliation adjusts the counter (TS-17, FR-33, FR-42)

```mermaid
sequenceDiagram
    participant TIM as Timer
    participant REC as Counter and reconciliation
    participant ENG as Status engine
    participant DB as PostgreSQL
    participant AUD as Audit
    participant HUB as Realtime hub

    TIM->>REC: every 10 s
    REC->>ENG: camera free count, unknown count
    ENG-->>REC: camera free 6, unknown 0
    REC->>REC: counter free 9, difference 3 > 2
    REC->>DB: set occupied so that free = 6
    REC->>DB: insert reconciliation (adjusted, 9 → 6)
    REC->>AUD: entry: actor system, before 9, after 6
    REC->>HUB: counter changed
```

### 10.4 Exit and payment (TS-20, FR-20 – FR-24)

```mermaid
sequenceDiagram
    participant APP as Driver app
    participant SES as Sessions and guarantees
    participant PAYM as Payments
    participant PROV as Payment provider
    participant DB as PostgreSQL

    APP->>SES: POST /sessions/{id}/exit
    SES->>DB: fix amount at tariff, valid 15 min
    SES-->>APP: time parked, amount
    APP->>PAYM: POST /sessions/{id}/payment
    PAYM->>PROV: create payment (amount, session reference)
    PROV-->>PAYM: payment page URL
    PAYM-->>APP: payment page URL
    APP->>PROV: driver pays on the provider's page
    PROV->>PAYM: callback (signed)
    PAYM->>PAYM: check signature, amount, reference
    PAYM->>DB: payment confirmed; session paid; account_id cleared
    APP->>SES: GET /sessions/current
    SES-->>APP: paid
```

### 10.5 The operator closes spaces for snow (TS-06, TS-07, FR-38, FR-42)

```mermaid
sequenceDiagram
    participant WEB as Operator panel
    participant AUTH as Auth and access
    participant CLO as Closures
    participant AUD as Audit
    participant ENG as Status engine
    participant CNT as Counter
    participant HUB as Realtime hub
    participant APP as Driver app

    WEB->>AUTH: POST /closures (spaces 4–5, reason)
    AUTH->>AUTH: session valid, role operator
    AUTH->>CLO: forward request
    alt reason is empty
        CLO-->>WEB: 422 reason required
    else reason given
        CLO->>CLO: save closure
        CLO->>AUD: record entry with reason
        CLO->>ENG: recompute spaces 4–5
        CLO->>CNT: usable − 2
        ENG->>HUB: spaces 4–5 temporarily unavailable
        HUB->>APP: state and reason "snow"
        CLO-->>WEB: 201 created
    end
```

### 10.6 The edge device loses internet for 10 minutes (TS-12, NFR-04)

```mermaid
sequenceDiagram
    participant EDGE as Edge device
    participant BOX as Outbox
    participant ING as Ingest
    participant ENG as Status engine
    participant CNT as Counter

    EDGE--xING: internet down
    Note over ENG,CNT: after 10 s: spaces unknown,<br/>counter unknown, no guarantees
    loop while offline
        EDGE->>BOX: store observations and gate events
    end
    EDGE->>ING: internet back, send batches in order
    ING->>ING: observations older than 10 s → history only
    ING->>CNT: gate events applied in order
    ING->>ENG: newest observations → current state
    EDGE->>BOX: delete sent items after 200 OK
```

---

## 11. Architecture Decisions

| ID | Decision | Alternatives considered | Why this one | Consequences |
|---|---|---|---|---|
| AD-1 | Image processing on an edge device at the site, for space and gate cameras | Cloud processing; cameras with built-in classification | Images stay on site (FR-36, NFR-06); works offline (NFR-04); less traffic | Hardware to install and maintain; needs remote updates (Section 13.2) |
| AD-2 | Modular monolith backend | Microservices | Two developers, one site, small load; one deploy and one database | Modules must keep clear boundaries (Section 5.2) |
| AD-3 | Freshness enforced at edge, backend, and app | Backend only | Each link can fail separately; one check cannot cover all of them | Same rule in three places; tested by TS-02, TS-03, TS-11 |
| AD-4 | Fixed precedence: closure → correction → fresh detection → unknown | Last write wins | Predictable, testable, explainable to drivers | Corrections need an expiry |
| AD-5 | REST + WebSocket | Polling; manual refresh | Change in seconds without draining battery (technology comparison, Decision 7) | Reconnect logic and snapshot on connect |
| AD-6 | PostgreSQL, append-only audit log | MongoDB; time-series database | Relations between spaces, sessions, corrections, and log; database rights protect the log | Schema migrations needed |
| AD-7 | Driver account = keyed hash of the phone number; sessions unlinked after payment | No accounts; accounts with name and car | Needed to tie entry and payment to a person, with the least personal data (FR-01, FR-03, FR-24) | No trip history, no personal features |
| AD-8 | Gate counter for guarantees, reconciled with space cameras every 10 s | Camera free count only; gate counter only | The counter sees a car at the gate before it parks; the cameras stop counting errors from adding up | Two sources to keep consistent; tolerance of 2 to tune |
| AD-9 | Provider's hosted payment page, signed server callback | Card form in the app via provider SDK; own card processing | No card data in the system, smallest compliance burden (FR-23) | Driver leaves the app screen for the payment page |
| AD-10 | Route computed in the app on a lane graph from the layout | Straight-line distance; server-side routing | Correct along lanes; re-routes at once on a WebSocket change | Lane graph must be calibrated by the administrator |
| AD-11 | FastAPI (proposed) | NestJS (Node.js) | Same language as edge and ML; REST and WebSocket built in; OpenAPI docs generated | To be recorded in the technology comparison |

---

## 12. Quality Attributes

### 12.1 Latency budget (NFR-02)
NFR-02 allows a median of 3 s from a physical change to the app. FR-27 requires 3 equal frames before a change, so the edge device classifies at **1 frame per second**, which also meets the "about once per second" rule (FR-26).

| Step | Expected time |
|---|---|
| Smoothing: 3 frames at 1 fps | about 2–3 s |
| Inference for 15–30 crops | under 0.3 s (to be measured) |
| Upload | under 0.3 s |
| Status engine and push | under 0.2 s |
| **Total, typical** | **about 3 s** |

There is no margin. If the measured median is above 3 s, the options are 2 fps capture, a shorter smoothing window, or relaxing NFR-02. Measured in Stage C of the verification plan.

### 12.2 Failure behaviour
The system's rule for every failure is the same: **show `unknown`, never a wrong state, and give no guarantee that cannot be kept**.

| Failure | Detected by | What drivers see | What the operator sees |
|---|---|---|---|
| Space camera dark, covered, or moved | Edge view checker | Affected spaces `unknown` (view_lost) | Reason on the live scheme |
| Model unsure | Edge confidence filter | Space `unknown` (low_confidence) | Reason on the live scheme |
| Gate camera lost | No gate heartbeat for 10 s | "Free spaces unknown", entry not guaranteed | Gate camera fault |
| Edge device off or site internet down | Backend sweeper | All spaces `unknown` + warning; counter unknown | Device last seen time |
| Edge device clock wrong | Ingest time check | Spaces `unknown` after 10 s | Device flagged with clock error |
| Counter drifts from the cameras | Reconciliation | Corrected counter within 10 s | Adjustment in the log and the report |
| Payment provider down | Payments module | "Payment unavailable, try again"; session stays open, amount kept | Failed payment attempts |
| SMS provider down | Auth module | New sign-ins fail with "try later"; signed-in drivers are not affected | Failed SMS sends |
| Phone loses network | Mobile app check | Spaces `unknown` after 10 s, last update time shown | — |
| Backend server down | Mobile app check | Spaces `unknown`, "no connection"; entry and payment unavailable | Panel unavailable |
| Database down | Backend health check | Same as server down | Same |

### 12.3 Security and personal data
- **Edge device:** unique token per device, stored hashed; may call only I1 and I2.
- **Drivers:** sign-in by SMS code (code stored hashed, valid 5 min, 5 attempts, at most 3 codes per number per hour: NFR-09); phone stored as a keyed hash; driver token valid until sign-out or 30 days (proposed); driver tokens cannot call operator endpoints.
- **Operators:** argon2 or bcrypt password hashes; token with 15-minute idle timeout (NFR-12); admin functions need the `admin` role.
- **Payments:** amount set by the server; callback signature checked; callbacks idempotent; card data only on the provider's side (NFR-08).
- **Public endpoints:** rate limited.
- **Audit:** no UPDATE or DELETE rights on `audit_log` for the application database user (FR-42).
- **Transport:** HTTPS and WSS only.
- **Images:** processed on the edge device in memory only (FR-36); plates are not read.
- **Hosting:** server in the Republic of Kazakhstan (NFR-07); provider to be confirmed with the supervisor.

### 12.4 Testability
- The edge frame sources can play recorded video instead of live streams, so TS-02 to TS-05 and TS-16 run the same way every time, including injected single-frame errors and staged gate passes.
- The status engine, the counter, the guarantee rule, the reconciliation rule and the tariff calculation are pure functions and are unit-tested without a database.
- The route is a pure function of (lane graph, space states) and is unit-tested on fixed layouts (TS-19).
- Payments are tested against the provider's test mode, including declined payments and forged callbacks (TS-20, TS-21).
- The backend exposes its OpenAPI schema, used to test the mobile app and panel against a mock server.

---

## 13. Deployment and Operations

```mermaid
flowchart LR
    subgraph SITE[Partner site]
        SCAM[Space cameras] --> EDGE[Edge device<br/>Docker: edge-agent<br/>NTP client, VPN client]
        GCAM[Gate camera] --> EDGE
    end
    subgraph SRV[Server in Kazakhstan]
        NGINX[Nginx<br/>TLS, static panel] --> APIC[Docker: backend]
        APIC --> PG[(Docker: PostgreSQL<br/>daily backup)]
    end
    EDGE -->|HTTPS| NGINX
    PHONE[Driver phones] -->|HTTPS / WSS| NGINX
    BROWSER[Operator browser] -->|HTTPS / WSS| NGINX
    APIC -->|HTTPS| PAYP[Payment provider]
    PAYP -->|HTTPS callback| NGINX
    APIC -->|HTTPS| SMSP[SMS provider]
    PHONE -->|HTTPS| PAYP
    TEAM[Team] -.->|VPN: updates, diagnostics| EDGE
```

### 13.1 Runtime
- One virtual server with Docker Compose: Nginx, backend, PostgreSQL. Daily database backup.
- The edge device runs one container that starts automatically after power loss.
- Edge hardware (proposed): mini PC or Jetson-class board, chosen after inference time for all space cameras and the gate camera is measured.
- Logs and uptime checks measure availability (NFR-13).
- CI (proposed: GitHub Actions) runs tests on every pull request.
- Secrets (payment provider keys, the phone hash key, the SMS provider key) are kept in environment files on the server, not in git.

### 13.2 Remote updates
The edge device connects to the team over a VPN (proposed: WireGuard or Tailscale). A new model or fix is installed by pulling a new container image, without a site visit.

### 13.3 Accepted trade-off
One server is a single point of failure. This is accepted for the pilot: the availability target is 95% (NFR-13), and when the server is down drivers see `unknown` and no guarantee, not wrong data (Section 12.2).

---

## 14. Interfaces

| ID | Interface | Between | Protocol and access |
|---|---|---|---|
| I1 | Observation and gate event ingest | Edge → Ingest | HTTPS POST, device token |
| I2 | Device configuration | Edge → Layout and devices | HTTPS GET, device token |
| I3 | Driver API | Mobile app → Backend | HTTPS REST; read endpoints public and rate limited, session and payment endpoints with driver token |
| I4 | Live updates | Realtime hub → apps | WSS; public for drivers, token for operators |
| I5 | Operator and admin API | Operator panel → Backend | HTTPS REST, user token |
| I6 | SMS sending | Auth and access → SMS provider | HTTPS, provider API key |
| I7 | Payments | Payments ↔ provider; app → provider's page | HTTPS; provider API key; signed callback |
| I8 | Map tiles | Mobile app → Map provider | HTTPS, provider key |

### 14.1 I1: ingest
`POST /api/v1/ingest`, header `Authorization: Device <token>`.

```json
{
  "device_id": "edge-01",
  "sent_at": "2026-11-12T08:15:03Z",
  "observations": [
    { "space_id": 12, "observed_at": "2026-11-12T08:15:02Z", "state": "occupied", "confidence": 0.97 },
    { "space_id": 13, "observed_at": "2026-11-12T08:15:02Z", "state": "unknown", "confidence": 0.61, "reason": "low_confidence" }
  ],
  "gate_events": [
    { "event_id": "g-000123", "crossed_at": "2026-11-12T08:15:01Z", "direction": "in", "confidence": 0.93 }
  ],
  "cameras": [
    { "camera_id": "gate-1", "ok": true }
  ]
}
```

Idempotent by (`device_id`, `space_id`, `observed_at`) for observations and by (`device_id`, `event_id`) for gate events: a retry does not create duplicates.

### 14.2 I3 and I5: REST endpoints

| Method and path | Access | Purpose | Use case |
|---|---|---|---|
| `GET /api/v1/parkings` | public | Map marker with counter | UC-02 |
| `GET /api/v1/parkings/{id}` | public | Layout, lane graph, tariff | UC-03, UC-04 |
| `GET /api/v1/parkings/{id}/states` | public | Current states with source, time, reason; counter | UC-03, UC-10 |
| `POST /api/v1/auth/sms/request`, `POST /api/v1/auth/sms/verify` | public | Send code; check code and consent, get driver token | UC-01 |
| `DELETE /api/v1/me` | driver | Delete account | UC-08 |
| `POST /api/v1/sessions` | driver | Entry mark; returns entry time and guarantee | UC-05 |
| `GET /api/v1/sessions/current` | driver | Open session and its status | UC-05, UC-06 |
| `POST /api/v1/sessions/{id}/exit` | driver | Fix the amount | UC-06 |
| `POST /api/v1/sessions/{id}/payment` | driver | Create payment, get the provider's page URL | UC-06 |
| `POST /api/v1/sessions/{id}/no-space` | driver | Report no free space (guaranteed session) | UC-07 |
| `POST /api/v1/payments/callback` | provider signature | Payment result | UC-06 |
| `POST /api/v1/auth/login`, `POST /api/v1/auth/logout` | public / operator | Operator session | UC-09 |
| `POST /api/v1/closures`, `DELETE /api/v1/closures/{id}` | operator | Open or remove a closure | UC-11, UC-12 |
| `POST /api/v1/corrections`, `DELETE /api/v1/corrections/{id}` | operator | Create or remove a space correction | UC-13 |
| `POST /api/v1/counter/corrections` | operator | Correct the counter | UC-14 |
| `GET /api/v1/audit?from=&to=` | operator | Action log | UC-15 |
| `GET /api/v1/reports/quality?from=&to=` | operator | Data quality report | UC-16 |
| `GET /api/v1/spaces/{id}/history?from=&to=` | operator | State history | UC-10 |
| `POST /api/v1/users` | admin | Operator accounts | UC-17 |
| `PUT /api/v1/parkings/{id}/layout`, `PUT /api/v1/parkings/{id}/tariff` | admin | Spaces, polygons, lanes, cameras; tariff | UC-18 |
| `POST /api/v1/devices` | admin | Register a device; token shown once | UC-19 |

### 14.3 I4: WebSocket
`/ws/parkings/{id}`. On connect the server sends a full snapshot, then only changes:

```json
{ "type": "space_state", "space_id": 12, "state": "unknown", "source": "system", "reason": "stale", "state_time": "2026-11-12T08:14:31Z" }
{ "type": "counter", "available": true, "free": 6, "occupied": 16, "usable": 22, "source": "reconciliation", "updated_at": "2026-11-12T08:14:40Z" }
{ "type": "parking_warning", "parking_id": 1, "all_unknown": true }
```

After a reconnect the client gets a new snapshot, so a missed message cannot leave it with an old state. The payment result is read with `GET /api/v1/sessions/current` after the provider's page closes.

---

## 15. Alignment Check

Requirements → use cases → components → data → scenarios:

| Requirement | Use case | Components | Data | Test scenario |
|---|---|---|---|---|
| FR-01 SMS sign-in | UC-01 | Auth and access | `driver_account`, `sms_code` | TS-14 |
| FR-02 Consent | UC-01 | Auth and access, Mobile app | `driver_account.consent_at` | TS-14 |
| FR-03 No name, no car number | UC-01 | Auth and access | `driver_account` | TS-15 |
| FR-04 Delete account | UC-08 | Auth and access | `driver_account` | TS-25 |
| FR-05 Map marker with counter | UC-02 | Mobile app, Counter | `parking`, `counter` | TS-23 |
| FR-06 Scheme with states | UC-03 | Mobile app, Layout, Status engine | `space`, `space_state` | TS-01 |
| FR-07 States visually distinct | UC-03 | Mobile app | — | TS-23 |
| FR-08 Source and time | UC-03 | Mobile app, Status engine | `space_state` | TS-23 |
| FR-09 Stale → Unknown | UC-03, UC-22 | Status engine, Mobile app | `space_state`, `state_history` | TS-02 |
| FR-10 Parking warning | UC-03 | Status engine, Realtime hub, Mobile app | `space_state` | TS-02 |
| FR-11 Update without refresh | UC-03 | Realtime hub | — | Metric "status latency" |
| FR-12 Closure reason shown | UC-03 | Closures, Mobile app | `closure.reason` | TS-06 |
| FR-13 Brief network loss | UC-03 | Mobile app | — | TS-11 |
| FR-14 Route to nearest free | UC-04 | Mobile app, Layout | `lane_node`, `lane_edge` | TS-19 |
| FR-15 Re-route | UC-04 | Mobile app, Realtime hub | — | TS-19 |
| FR-16 No free space message | UC-04 | Mobile app | — | TS-19 |
| FR-17 Entry mark | UC-05 | Sessions and guarantees | `parking_session` | TS-18 |
| FR-18 Guarantee shown | UC-05 | Sessions and guarantees, Mobile app | `parking_session.guaranteed` | TS-18 |
| FR-19 One open session | UC-05 | Sessions and guarantees | `parking_session` | **none yet** |
| FR-20 Amount at tariff | UC-06 | Sessions and guarantees | `tariff`, `parking_session` | TS-20 |
| FR-21 Pay through provider | UC-06 | Payments | `payment` | TS-20, TS-21 |
| FR-22 Charged = shown | UC-06 | Payments | `payment.amount` | TS-20 |
| FR-23 No card data | UC-06 | Payments, Mobile app | `payment` | TS-15 |
| FR-24 No trip history | UC-06 | Sessions and guarantees | `parking_session.account_id` | TS-15, TS-20 |
| FR-25 Report no free space | UC-07 | Sessions and guarantees, Operator panel | `parking_session.no_space_reported_at` | **none yet** |
| FR-26 Per-space detection ~1/s | UC-20 | Edge space pipeline and uploader, Ingest | `observation` | TS-01, metric "update interval" |
| FR-27 Temporal smoothing | UC-20 | Edge smoother | — | TS-05 |
| FR-28 Low confidence → Unknown | UC-20 | Edge confidence filter | `observation.reason` | TS-04 |
| FR-29 Loss of view → Unknown | UC-20 | Edge view checker | `observation.reason` | TS-03, TS-04 |
| FR-30 Gate line crossing | UC-21 | Edge gate pipeline, Ingest | `gate_event` | TS-16 |
| FR-31 Counter | UC-21 | Counter and reconciliation | `counter` | TS-16, TS-24 |
| FR-32 Guarantee rule | UC-05 | Sessions and guarantees, Counter | `guarantee_hold`, `parking_session` | TS-18 |
| FR-33 Reconciliation | UC-23 | Counter and reconciliation, Audit | `reconciliation`, `audit_log` | TS-17 |
| FR-34 Skip when all unknown | UC-23 | Counter and reconciliation | `reconciliation` | TS-02 |
| FR-35 Status history | UC-10 | Status engine, Ingest | `state_history`, `observation` | **none yet** |
| FR-36 No stored images | UC-20, UC-21 | Edge device | — | TS-15 |
| FR-37 Operator-only panel | UC-09, UC-17 | Auth and access | `user_account` | TS-09 |
| FR-38 Closure with reason | UC-11, UC-24 | Closures, Audit, Counter | `closure`, `audit_log` | TS-06, TS-07 |
| FR-39 Remove closure | UC-12 | Closures, Status engine, Counter | `closure.closed_at` | TS-24 |
| FR-40 Space correction | UC-13, UC-24 | Corrections, Audit | `correction` | TS-08 |
| FR-41 Counter correction | UC-14, UC-24 | Corrections, Counter, Audit | `counter`, `audit_log` | TS-22 |
| FR-42 Action log | UC-15, UC-24 | Audit | `audit_log` | TS-08, TS-17, TS-22 |
| FR-43 Operator overview | UC-10 | Operator panel | `space_state`, `counter`, `reconciliation`, `camera` | **none yet** |
| FR-44 Data quality report | UC-16 | Reports | `state_history`, `observation`, `correction`, `reconciliation`, `parking_session` | TS-13 |
| NFR-01 Accuracy | UC-20 | Edge classifier | `observation` | Metrics, plan Section 5 |
| NFR-02 Latency ≤ 3 s | UC-03 | Whole pipeline | — | Metric "status latency" |
| NFR-03 Gate counting accuracy | UC-21 | Edge gate pipeline | `gate_event` | TS-16, metric "gate counting accuracy" |
| NFR-04 Offline 10 min | UC-20, UC-21 | Edge outbox, Ingest | `observation`, `gate_event` | TS-12 |
| NFR-05 Protected log | UC-15 | Audit | `audit_log` | TS-08 |
| NFR-06 Data minimization | — | Edge device, Auth, Payments, Sessions | — | TS-15 |
| NFR-07 Hosting in Kazakhstan | — | Deployment | — | Document check |
| NFR-08 Payment security | UC-06 | Payments | `payment` | TS-21 |
| NFR-09 SMS abuse protection | UC-01 | Auth and access | `sms_code` | TS-14 |
| NFR-10 Android and iOS | UC-02 | Mobile app | — | Installation check |
| NFR-11 Small screens | UC-03 | Mobile app | — | Layout check |
| NFR-12 Operator session timeout | UC-09 | Auth and access | — | TS-10 |
| NFR-13 Availability 95% | — | Deployment, monitoring | logs | Log analysis |
| NFR-14 Russian and English | UC-03 | Mobile app | — | Not planned (priority C) |

**Result:** every requirement maps to at least one component, and every use case maps to a requirement or to a setup need. Every table is used by at least one use case. Four requirements (FR-19, FR-25, FR-35, FR-43) have no test scenario in the current verification plan yet; scenarios for them are proposed to the verification plan separately.

---

## 16. Architecture Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Latency above 3 s with 3-frame smoothing | NFR-02 not met | Measure early; 2 fps or shorter window (Section 12.1) |
| Edge hardware too slow for all space cameras plus the gate tracker | Fewer frames, higher latency, missed crossings | Measure inference first; smaller model, stronger device, or a second edge device |
| Partner cannot install cameras above every space | No per-space data | Agree on the camera set-up before development; reduce the number of spaces in scope |
| Gate counting errors larger than the tolerance | Frequent adjustments; guarantees refused or wrong | Measure on recorded passes (TS-16); tune the line position and the tracker |
| Camera moved by maintenance | Polygons no longer match | View checker sets `unknown`; admin recalibrates (UC-18) |
| Site loses power or internet often | Long Unknown periods; no guarantees | Outbox keeps data; Unknown is shown honestly; measured in the report |
| Payment provider onboarding takes long | No real payments in the pilot | Start onboarding with the partner early; test mode until the contract is signed |
| Hosting in Kazakhstan not confirmed | NFR-07 at risk | Decide the provider with the supervisor before deployment |

---

## 17. Repository Layout (proposed)

```
backend/      Backend application, migrations, tests
edge/         Edge agent: frame sources, classifier, smoothing, gate counter, outbox
ml/           Training and evaluation scripts (no images in git)
mobile/       Driver app
operator-web/ Operator panel
deploy/       Docker Compose, Nginx config
docs/         Project documents
```

## 18. Open Questions
- Backend framework: FastAPI (proposed) or NestJS.
- Mobile framework: React Native or Flutter.
- Edge hardware model, after inference time is measured.
- Hosting provider in Kazakhstan, to be confirmed with the supervisor.
- Payment provider and SMS provider, chosen with the partner.
- Map provider for the app (technology comparison, Decision 13).
- Freshness limit (proposed: 10 s), correction expiry (proposed: 15 minutes), guarantee hold (proposed: 2 minutes), amount validity (proposed: 15 minutes).
- Tariff rounding rule and any free minutes, set by the partner.
- What a driver gets when a guarantee fails; rules for unpaid exits and forgotten entry marks.
- Retention for raw observations (proposed: 90 days) and for unlinked sessions.
- How often the camera streams may be read without affecting the partner's systems.
