# Requirements Specification

## 1. Purpose and Scope
This document lists the functional and non-functional requirements for the pilot version of the system: a smart parking service for one parking area (15–30 spaces) of a business center in Astana. The driver sees how many spaces are free and how fresh that information is, drives to the nearest free space, parks, and pays on exit. The operator manages spaces, parking sessions, and data quality. Each requirement has a priority and an acceptance criterion that can be verified.

**Main idea:** the app shows not only "free" or "occupied" but also how fresh the data is. If the data is stale or the camera does not respond, the space is shown as **Unknown**, never as free.

**There is no booking.** A space is not reserved for the driver; the app shows the current state and a route to the nearest free space.

**Scope reference:** `docs/01-proposal/proposal.md`, Section 8.
**Decisions reference:** `docs/04-technology_comparison/technology_comparison.md`.

## 2. Priority Definitions
- **Must (M):** required for the pilot; without it the system cannot be evaluated.
- **Should (S):** important for usefulness; included if time allows.
- **Could (C):** improves the system; excluded from the pilot if necessary.

## 3. Definitions

### 3.1 Space states
Every parking space is always in exactly one of four states:

| State | Meaning |
|---|---|
| Free | The latest valid observation shows the space is empty and usable |
| Occupied | The latest valid observation shows a vehicle in the space |
| Temporarily unavailable | Closed by the operator (snow, repair, or other reason) |
| Unknown | No valid observation within the freshness limit, or the camera cannot see the space |

**Freshness limit:** 30 seconds. With an observation every 5 seconds, this allows up to five missed observations before a space is marked *Unknown*. The last known value must never be shown as current.

### 3.2 Parking summary
The summary is shown under the parking point on the city map: **"free 12, occupied 8, updated 15 s ago"**. If the parking's last valid update is older than 30 seconds, the numbers are replaced with **"unknown"**. Spaces that are *Temporarily unavailable* or *Unknown* are not counted as free.

### 3.3 Entry mode
The pilot supports two entry modes. The partner site uses one of them; the choice is a setting, not a code change.

| Mode | Entry | Exit |
|---|---|---|
| A. Plate recognition | The entry camera reads the plate and records the entry time | The exit camera reads the plate and records the exit time |
| B. In-app check-in | The driver taps "I have entered" in the app | The driver taps "I am leaving" in the app |

### 3.4 Parking session
A parking session is one stay of one vehicle: from entry to exit. Its states are:

| Session state | Meaning |
|---|---|
| Open | The vehicle has entered and has not left |
| Awaiting payment | Exit is recorded, the amount is calculated, payment has not succeeded yet |
| Paid | Payment succeeded; exit is allowed |
| Payment failed | The last payment attempt failed; exit is not allowed; the operator sees the session |
| Needs review | Plate not recognized, entry without exit, or another case for the operator |
| Closed | The vehicle has left; the session is final |

### 3.5 Tariff (proposed)
500 ₸ per hour. Time is rounded down to full hours if the remainder is 15 minutes or less, otherwise up. Example: 2 h 10 min → 2 h → **1 000 ₸**. The tariff is set by the operator and stored with each session at entry, so a later change does not affect open sessions.

## 4. Functional Requirements

### 4.1 Driver app: map and availability

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-01 | The app opens on a 2GIS city map with parking points; in the pilot there is one point | M | On start, the map shows the pilot parking within 3 seconds on a normal network |
| FR-02 | Under each parking point the app shows the summary "free N, occupied M, updated X s ago" | M | Numbers and age match the backend data; the age updates every second |
| FR-03 | If the parking's data is older than 30 seconds, the summary shows "unknown" instead of numbers | M | With the camera disconnected for longer than 30 seconds, the summary shows "unknown" within 10 seconds |
| FR-04 | The map shows gas stations and EV charging stations, each type with its own icon | S | Both types are visible near the pilot site and a tester tells them apart in 9 out of 10 trials |
| FR-05 | When the driver selects a parking, the app opens a schematic of its 15–30 spaces, each colored by state | M | Every space is shown with one of the four states, matching the backend data |
| FR-06 | The four space states are visually distinct | M | A tester identifies the four states correctly in at least 9 out of 10 trials |
| FR-07 | The schematic shows the time of the last valid observation for the area and for each space | M | Timestamp is visible; it updates when new data arrives |
| FR-08 | A space with data older than 30 seconds is shown as Unknown, not with its last known state | M | With the camera disconnected for longer than 30 seconds, all affected spaces show Unknown within 10 seconds |
| FR-09 | The app updates states and the summary without a manual refresh | M | A change on the backend appears in the app within 5 seconds in 95% of test changes under normal network conditions |
| FR-10 | For a temporarily unavailable space, the app shows the reason entered by the operator | S | Reason text is shown for closures that have one |
| FR-11 | When the network is briefly lost, the app shows the last data with its age and marks stale items Unknown | S | With the network off for 1 minute, the app does not present old data as current |

### 4.2 Driver app: route to a free space

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-12 | The schematic has a button "Route to the nearest free space" | M | The button is visible on the schematic screen |
| FR-13 | If there are free spaces, the app builds a 2GIS route to the parking entrance and highlights the nearest free space on the schematic | M | The highlighted space is a Free space with the shortest walking/driving distance from the entrance (distances are part of the layout) |
| FR-14 | If there are no free spaces, the app shows "no free spaces" and does not offer a route | M | With all spaces Occupied, Unavailable or Unknown, the button is replaced by the message and no route is built |
| FR-15 | If the target space stops being Free while the driver is on the way, the app switches the target to the next nearest free space and tells the driver | M | In a test where the target space turns Occupied, a new target is shown within 5 seconds; if no free space is left, the driver sees "no free spaces" |
| FR-16 | Unknown spaces are never chosen as a route target | M | In a test where only Unknown spaces remain, no route is offered |

### 4.3 Driver app: account, session, and payment

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-17 | The driver signs in with a phone number and a one-time SMS code and adds the license plate of the vehicle | M | Without an added plate, entry by plate (mode A) cannot be linked to the driver; the app explains this |
| FR-18 | Viewing the map, schematic and route does not require signing in | M | A new user sees the map and route without an account |
| FR-19 | In mode B, the driver records entry by tapping "I have entered" while within the parking area | M | Entry time is recorded; the button is not available more than 200 m from the parking |
| FR-20 | During an open session, the app shows how long the vehicle has been parked | M | The timer matches the entry time recorded by the backend within 1 second |
| FR-21 | On exit, the app shows the parking time and amount, for example "2 h 10 min, 1 000 ₸" | M | Shown within 5 seconds of the exit event; the amount matches the tariff (Section 3.5) |
| FR-22 | The driver pays through the payment provider; in the pilot the provider runs in test mode with no real money | M | A test payment changes the session to Paid; no real charge is made |
| FR-23 | After a successful payment, the app shows "exit allowed" | M | Shown within 5 seconds of the provider's confirmation |
| FR-24 | If payment fails, the app shows "payment failed, amount due: X" and exit is not allowed | M | With a test card that the provider declines, the session becomes Payment failed and the message is shown |
| FR-25 | A session is never charged twice | M | Repeating the payment request, or a duplicated provider callback, results in exactly one successful charge per session |
| FR-26 | The driver sees the history of their sessions with time and amount | C | Past sessions are listed with entry, exit, amount and payment state |

### 4.4 Entry, exit, and barrier

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-27 | In mode A, the entry camera reads the plate and the system opens a session with the entry time | M | For a test vehicle, a session appears within 5 seconds of passing the entry camera |
| FR-28 | In mode A, the exit camera reads the plate, the system finds the open session, records the exit time and calculates the amount | M | Amount and duration are correct for test sessions of 10 min, 1 h 15 min, and 2 h 10 min |
| FR-29 | If the plate is not recognized or no open session is found, the session goes to Needs review | M | The case appears in the operator panel within 5 seconds |
| FR-30 | The barrier is simulated: after a successful payment, the operator screen shows "open" for that exit | M | "Open" appears within 5 seconds of payment confirmation; it never appears for an unpaid session unless the operator allows exit manually |

### 4.5 Operator web panel

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-31 | The operator logs in with an account and sees only the parkings assigned to them | M | A user without assignment cannot view or edit a parking |
| FR-32 | The operator sees on one screen: all spaces with states and freshness, the free/occupied counter, and open sessions | M | Screen loads within 3 seconds |
| FR-33 | The operator can mark a space or the whole area as Temporarily unavailable, with a required reason (for example snow or repair) | M | Saving without a reason is rejected; the change appears in the app within 5 seconds |
| FR-34 | The operator can remove a temporary closure | M | After removal, the space returns to its detected state within 5 seconds |
| FR-35 | The operator can correct a wrong camera state, with a required reason | M | The correction is shown in the app; the original detected value is kept in the log |
| FR-36 | The operator sees a list of sessions that need attention: plate not recognized, payment failed, entry without exit | M | Every such session appears in the list until the operator resolves it |
| FR-37 | The operator can resolve a session: enter the plate manually, allow exit with a reason, or close the session with a reason | M | Every action requires a reason and is written to the log; allowing exit shows "open" on the barrier screen |
| FR-38 | The system keeps a log of all operator actions: who, when, what, and why | M | Every manual action creates a log entry; entries cannot be edited or deleted through the interface |
| FR-39 | The operator sees a data quality report for a chosen period: share of Unknown time, number of corrections, number of failed plate recognitions | M | Report generated for any period in the pilot with the listed values |
| FR-40 | The operator can set the tariff | S | A new tariff applies only to sessions opened after the change |

### 4.6 Detection and processing

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-41 | The system determines the state of each space from camera images at a fixed interval, using a small CNN | M | Each space receives an observation at least every 5 seconds while the camera is connected |
| FR-42 | The system applies temporal smoothing so a single unreliable frame does not change the state | M | On a recorded sequence with injected single-frame errors, the state does not change for errors shorter than 3 consecutive frames |
| FR-43 | When the model's confidence is below a threshold, the system reports Unknown instead of a guess | M | Frames with confidence below 0.85 result in Unknown; the threshold is tuned on the validation set |
| FR-44 | The system detects loss of view (camera moved, blocked, or image dark) and reports Unknown for the affected spaces | M | Covering or moving the camera produces Unknown within 30 seconds |
| FR-45 | The system stores status history with timestamps | S | History for any space can be retrieved for a chosen time range |
| FR-46 | The system does not store camera images by default | M | After a test day, no image files are present in the storage location |
| FR-47 | The CNN is compared with a classical baseline (SVM on hand-crafted features) on the same local test set: day, night, snow | M | Both results are reported per condition in the evaluation |

## 5. Non-functional Requirements

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| NFR-01 | Classification accuracy, measured on local images | M | Per-space accuracy at least 90% in daylight and at least 85% at night and in snow; false-free rate (occupied shown as free) at most 5%. Must match `docs/08-verification_plan` |
| NFR-02 | Status latency: time from a physical change to its display in the app | M | Median latency at most 3 seconds, measured on site |
| NFR-03 | The local device works without internet for at least 10 minutes and resumes sending when the connection returns | S | No observations or gate events are lost after a 10-minute outage |
| NFR-04 | Operator actions are logged and the log is protected against change through the interface | M | See FR-38 |
| NFR-05 | Personal data is minimized: camera images are not stored; plate images are processed in memory and only the plate text is kept; drivers give consent at sign-up | M | Verified by inspection of storage and code; consent screen exists |
| NFR-06 | Personal data (phone numbers, plates, sessions) is stored on servers in the Republic of Kazakhstan | M | Hosting location is documented and confirmed with the supervisor |
| NFR-07 | Payment card data never passes through or is stored by the system; payment happens on the provider's side | M | Code and database inspection: no card numbers |
| NFR-08 | The driver app runs on Android and iOS | M | Installed and tested on at least one device of each |
| NFR-09 | The app is usable on screens from 5.0 inches (about 360 px width) | S | Layout checked on two screen sizes without overlapping elements |
| NFR-10 | Operator sessions expire after 15 minutes of inactivity; unauthenticated requests are rejected | M | Verified by test |
| NFR-11 | Service availability during the pilot | S | At least 95% of pilot hours, measured from logs |
| NFR-12 | Plate recognition accuracy in mode A | S | At least 90% of plates read correctly at entry and exit, day and night; failures are counted in the report (FR-39) |
| NFR-13 | Session and payment data retention | S | Plates and sessions are deleted or anonymized 90 days after the session ends (proposed) |
| NFR-14 | The interface is in Russian and Kazakh (English optional) | C | All driver screens available in both languages |

## 6. Traceability to the Problem

| Problem element | Requirements |
|---|---|
| Drivers cannot tell whether a space is usable before driving | FR-01, FR-02, FR-05, FR-06, FR-07 |
| Outdated information is shown as current | FR-03, FR-08, FR-09, FR-11, FR-43, FR-44 |
| Drivers make useless trips to a full parking | FR-02, FR-13, FR-14, FR-15, FR-16 |
| Paying and leaving takes time and goes wrong | FR-20 – FR-30 |
| Operators lack control over closures, corrections, and problem sessions | FR-32 – FR-38 |
| Winter conditions change usable capacity | FR-10, FR-33, NFR-01 |
| Data quality is not measured | FR-39, FR-45 |

## 7. Changes from the Previous Version
- **Added:** city map with 2GIS, gas stations and EV chargers; route to the nearest free space with re-routing; driver sign-in; entry and exit (plate recognition or in-app check-in); parking timer; tariff and amount; payment through a provider in test mode; simulated barrier; failed-payment handling without double charge; operator session review; failed recognitions in the quality report.
- **Changed:** the previous rule "license plates are not processed" (old NFR-05) is replaced by data minimization with consent, because plate recognition is now an entry option.
- **Not in scope:** booking or reserving a space; a physical barrier; real money; multiple parkings (the map supports them, the pilot has one).

## 8. Open Items
- Entry mode for the pilot (A or B) depends on whether the partner allows entry and exit cameras.
- Payment provider for test mode, to be chosen by the team.
- Tariff and rounding rule (Section 3.5) to be confirmed with the partner.
- Accuracy targets in NFR-01 and NFR-12 and the threshold in FR-43 must be the same as in the verification plan.
- NFR-06 depends on the hosting decision confirmed with the supervisor.
