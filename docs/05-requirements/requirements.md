# Requirements Specification

## 1. Purpose and Scope
This document lists the functional and non-functional requirements for the pilot: a smart parking service for **one pilot parking (15–30 spaces) of a business center in Astana**. A camera above each space detects whether it is occupied; a camera above the gate counts cars entering and leaving. The driver sees the free spaces, gets a route to the nearest one, marks entry in the app, and on exit pays the real amount through a payment provider. The operator closes spaces, corrects errors, and checks data quality. Each requirement has a priority and an acceptance criterion that can be verified.

**Main idea:** the app shows not only "free" or "occupied" but also **where the information comes from and when it was last updated**. If a camera is not sure or cannot see a space, the space is shown as **Unknown**, never as free.

**No booking.** A specific space is never reserved for a driver. The only promise the system makes is a **count guarantee**: a driver who entered while the free-space counter was above zero will find *some* free space (Section 3.3).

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
| Free | The latest valid reading of the space camera shows the space is empty |
| Occupied | The latest valid reading of the space camera shows a vehicle |
| Temporarily unavailable | Closed by the operator, with a reason (snow, repair, other) |
| Unknown | The camera is not sure (confidence below the threshold), cannot see the space (dark, covered, moved, offline), or has sent no reading for more than 10 seconds |

Every displayed state carries its **source** (camera, operator, system) and the **time of its last update**.

**Freshness limit:** 10 seconds. Space cameras are read about once per second, so this allows about ten missed readings before a space becomes *Unknown*. The last known value is never shown as current.

### 3.2 Free-space counter
The parking has one **counter** of free spaces, kept by the system:

- **Start value:** the number of spaces that the space cameras show as Free.
- **Entry:** the gate camera sees a car cross the entry line in the entry direction → counter − 1 (never below 0).
- **Exit:** the gate camera sees a car cross the exit line in the exit direction → counter + 1 (never above the number of open spaces).
- **Closures:** closing or reopening a free space changes the counter by the same number.
- **Occupied** = open spaces − counter.

The counter, unlike the camera count, already includes cars that have entered but are still driving to a space. The parking summary on the map is taken from the counter: **"free 12, occupied 8, updated 3 s ago"**.

### 3.3 Count guarantee
A driver who **entered while the counter was above zero** is guaranteed a free space in the parking. The guarantee is about the **number** of spaces, not a specific space: the driver takes whichever free space they find (the app suggests the nearest one). When the counter is 0, the app shows "no free spaces" and an entry is recorded as **not guaranteed**.

A **guarantee violation** is a guaranteed driver who could not find a free space. Violations are reported by the driver in the app (FR-28) and counted in the quality report.

### 3.4 Reconciliation
Every **10 seconds** the system compares the counter with the number of Free spaces from the space cameras. If they differ by **more than 2 spaces**, the counter is set to the camera value and the discrepancy (both values, the difference, the time) is written to the log. A difference of up to 2 is expected: these are cars between the gate and a space.

### 3.5 Parking session
A parking session is one stay of one driver, from the entry mark in the app to payment.

| Session state | Meaning |
|---|---|
| Open | The driver marked entry; the timer runs |
| Awaiting payment | The driver marked exit; the amount is calculated; payment has not succeeded yet |
| Payment failed | The last payment attempt failed; the driver can try again |
| Paid | Payment succeeded; the session is final and is unlinked from the driver's account |
| Expired | Open for more than 24 hours without an exit mark; closed without a charge and counted in the report (proposed) |

### 3.6 Tariff (proposed)
500 ₸ per hour. Time is rounded down to full hours if the remainder is 15 minutes or less, otherwise up; the first 15 minutes are free. Example: 2 h 10 min → 2 h → **1 000 ₸**. The tariff is set by the operator and fixed in the session at entry, so a later change does not affect open sessions.

### 3.7 What is stored about the driver
Only the **phone number** (the account login) and the **current session**. The system does **not** store the driver's name, the car's license plate, or a history of trips. After payment, the session is unlinked from the account and kept only as an anonymous accounting record (times, amount, provider payment id). Card data is handled only by the payment provider.

## 4. Functional Requirements

### 4.1 Driver app: map and summary

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-01 | The app opens on a 2GIS city map with one point: the pilot parking | M | On start, the map shows the pilot parking within 3 seconds on a normal network |
| FR-02 | Under the point the app shows the summary from the counter: "free N, occupied M, updated X s ago" | M | Numbers and age match the backend; the age updates every second |
| FR-03 | If the site has sent no update for more than 10 seconds, the summary shows "unknown" instead of numbers | M | With the edge device disconnected, the summary shows "unknown" within 12 seconds |

### 4.2 Driver app: space schematic

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-04 | Selecting the parking opens a schematic of its 15–30 spaces, each colored by state | M | Every space is shown with one of the four states, matching the backend |
| FR-05 | The four states differ in color and in shape or icon | M | A tester identifies the four states correctly in at least 9 out of 10 trials |
| FR-06 | Each space shows its source (camera, operator, system) and the time of its last update; the header shows the time of the newest update | M | Tapping a space shows source and time; values match the backend |
| FR-07 | A space without a reading for more than 10 seconds is shown as Unknown, not with its last state | M | With one space camera disconnected, that space shows Unknown within 12 seconds |
| FR-08 | States and the summary update without a manual refresh | M | A change on the backend appears in the app within 5 seconds in 95% of test changes on a normal network |
| FR-09 | For a temporarily unavailable space, the app shows the operator's reason | S | Reason text is shown for every closure |
| FR-10 | When the phone loses the network, the app keeps the last data with its age and marks items older than 10 s as Unknown | S | With the network off for 1 minute, no old data is presented as current |

### 4.3 Driver app: route to the nearest free space

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-11 | The schematic has a button "Route to the nearest free space" | M | The button is visible when at least one space is Free |
| FR-12 | The app highlights the nearest Free space on the schematic and shows the path to it from the entrance; outside the parking it builds a 2GIS route to the entrance | M | The highlighted space is the Free space with the shortest distance from the entrance (distances are part of the layout) |
| FR-13 | If no space is Free, the app shows "no free spaces" and offers no route | M | With all spaces Occupied, Unavailable or Unknown, no route is built |
| FR-14 | If the target stops being Free on the way, the app switches to the next nearest Free space and tells the driver | M | In a test where the target turns Occupied, a new target appears within 5 seconds; if none is left, "no free spaces" |
| FR-15 | Unknown spaces are never chosen as a target | M | With only Unknown spaces left, no route is offered |

### 4.4 Driver account

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-16 | The driver signs in with a phone number and a one-time SMS code | M | A correct code signs in; a wrong code is rejected; after 3 wrong codes the driver waits 5 minutes |
| FR-17 | The map, schematic and route work without an account | M | A new user sees them without signing in |
| FR-18 | The system does not store the driver's name, license plate, or trip history | M | Database and API inspection: no such fields; after payment the session has no link to the account |
| FR-19 | The driver can delete the account in the app | S | After deletion the phone number is no longer in the database |

### 4.5 Entry, exit and payment

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-20 | The driver marks entry with "I have entered" while within 200 m of the parking | M | Entry time is recorded; the button is disabled farther than 200 m |
| FR-21 | At entry the app shows whether the space is guaranteed: "Space guaranteed" if the counter was above 0 at entry, otherwise "No free spaces at entry, no guarantee" | M | Correct message in tests with counter 5 and counter 0 |
| FR-22 | During an open session the app shows the time since entry and the current amount | M | Timer matches the backend entry time within 1 second |
| FR-23 | The driver marks exit with "I am leaving"; the app shows the duration and amount, for example "2 h 10 min, 1 000 ₸" | M | Shown within 3 seconds; amount matches the tariff (Section 3.6) |
| FR-24 | The driver pays the amount with a real payment through the provider's payment page | M | A real payment changes the session to Paid; the money reaches the partner's merchant account |
| FR-25 | After a successful payment the app shows "Paid" and the provider's receipt | M | Shown within 5 seconds of the provider's confirmation |
| FR-26 | If payment fails, the app shows "payment failed, amount due: X" and lets the driver try again | M | With a declined card (provider test mode), the session becomes Payment failed and the message is shown |
| FR-27 | A session is never charged twice | M | Repeating the request, double tapping, or a duplicated provider callback gives exactly one successful charge |
| FR-28 | A driver with a guaranteed entry can report "I could not find a free space"; the report is logged as a guarantee violation and shown to the operator | M | The report appears in the operator panel within 5 seconds and in the quality report |

### 4.6 Counter, guarantee and reconciliation

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-29 | The gate camera counts a car only when it crosses the entry or exit line, and records the direction | M | Test passages: a car that stops, reverses or turns before the line is not counted; direction is correct |
| FR-30 | The counter changes by the rules in Section 3.2 and never goes below 0 or above the number of open spaces | M | Unit tests and a recorded sequence of 50 passages |
| FR-31 | Every entry event records the counter value before it; entries with a value above 0 are guaranteed; the guarantee is not tied to a specific space | M | Gate log shows `counter_before` and `guaranteed` for every entry |
| FR-32 | Every 10 seconds the counter is compared with the number of Free spaces from the cameras; a difference above 2 sets the counter to the camera value and writes the discrepancy to the log | M | Injected difference of 3 is corrected within 10 seconds and logged with both values; a difference of 2 is not corrected |
| FR-33 | If more than 20% of open spaces are Unknown, reconciliation is skipped and the skip is logged | S | With 5 of 20 spaces Unknown, no adjustment is made and a "skipped" entry appears (proposed threshold) |

### 4.7 Detection

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-34 | Each space camera is read about once per second and its image is classified as occupied or free by a small CNN with a confidence value | M | Each space receives a reading at least every 2 seconds while its camera works |
| FR-35 | A new state is accepted only after 3 equal consecutive readings | M | On a recorded sequence with injected single-frame errors, the state does not change |
| FR-36 | If the confidence is below the threshold, the reading is Unknown | M | Readings below 0.85 give Unknown; the threshold is tuned on the validation set |
| FR-37 | Loss of view (camera dark, covered, moved, or offline) gives Unknown for that space | M | Covering a camera gives Unknown within 10 seconds |
| FR-38 | Camera images are not stored | M | After a test day, no image files exist in any storage location |
| FR-39 | The CNN is compared with a classical baseline (SVM on hand-crafted features) on the same local test set: day, night, snow | M | Both results are reported per condition |
| FR-40 | The system keeps the history of displayed states with timestamps | S | History for any space can be retrieved for a chosen period |

### 4.8 Operator web panel

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-41 | The operator logs in and sees only the parkings assigned to them | M | A user without assignment cannot view or edit a parking |
| FR-42 | One screen shows all spaces with state, source and time, the counter, the camera count of Free spaces, and the result of the last reconciliation | M | Screen loads within 3 seconds |
| FR-43 | The operator can close a space (or several) with a required reason | M | Saving without a reason is rejected; the change reaches the app within 5 seconds |
| FR-44 | The operator can reopen a closed space | M | The space returns to its detected state within 5 seconds |
| FR-45 | The operator can correct a wrong space state, with a required reason; the detected value is kept; the correction expires after 15 minutes unless removed earlier (proposed) | M | The correction is shown in the app; the log keeps the detected value |
| FR-46 | The operator can correct the counter, with a required reason | M | The new value is applied and logged with the old value |
| FR-47 | The system keeps an action log: every operator action (who, when, what, before/after, why) and every automatic counter adjustment | M | Every manual action and adjustment creates an entry; entries cannot be edited or deleted through the interface |
| FR-48 | The operator sees a data quality report for a chosen period: share of Unknown time per space, number of corrections, reconciliation discrepancies (count and size), guarantee violations, failed payments | M | Report generated for any period of the pilot |
| FR-49 | The operator can set the tariff | S | A new tariff applies only to sessions opened after the change |

## 5. Non-functional Requirements

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| NFR-01 | Space classification accuracy on local images | M | Per-space accuracy ≥ 90% in daylight and ≥ 85% at night and in snow; false-free rate (occupied shown as free) ≤ 5%. Same numbers as `docs/08-verification_plan` |
| NFR-02 | Status latency: physical change to display in the app | M | Median ≤ 3 seconds, measured on site |
| NFR-03 | Gate counting accuracy | M | ≥ 98% of passages counted with the right direction in daylight, ≥ 95% at night and in snow |
| NFR-04 | The edge device works without internet for 10 minutes and resends readings and gate events when the connection returns | S | No gate events lost after a 10-minute outage |
| NFR-05 | The action log cannot be changed through the interface | M | The database user of the application has no UPDATE or DELETE rights on the log |
| NFR-06 | Data minimization: no camera images, no names, no plates, no trip history; only the phone number and the current session are linked to a person; consent at sign-up | M | Code and database inspection; consent screen exists |
| NFR-07 | Personal data (phone numbers, open sessions) is stored on servers in the Republic of Kazakhstan | M | Hosting location documented and confirmed with the supervisor |
| NFR-08 | Card data never passes through or is stored by the system; payment happens on the provider's page | M | Code and database inspection: no card numbers |
| NFR-09 | Payment results are accepted only from the provider's signed callback | M | A callback with a wrong signature is rejected |
| NFR-10 | The driver app runs on Android and iOS | M | Tested on at least one device of each |
| NFR-11 | The app is usable on screens from about 360 px width | S | No overlapping elements on two screen sizes |
| NFR-12 | Operator sessions expire after 15 minutes of inactivity; unauthenticated requests are rejected | M | Verified by test |
| NFR-13 | Service availability during the pilot | S | At least 95% of pilot hours, from logs |
| NFR-14 | The interface is in Russian and Kazakh (English optional) | C | All driver screens in both languages |

## 6. Traceability to the Problem

| Problem element | Requirements |
|---|---|
| Drivers cannot tell before arriving whether there is a free space | FR-01, FR-02, FR-04 – FR-06 |
| Outdated information looks current | FR-03, FR-06, FR-07, FR-10, FR-36, FR-37 |
| Drivers make useless trips and search inside the parking | FR-11 – FR-15, FR-21, FR-31 |
| A driver who entered still may not find a space | FR-29 – FR-33, FR-28 |
| Paying on exit takes time and goes wrong | FR-20, FR-22 – FR-27 |
| Personal data is collected without need | FR-18, FR-19, NFR-06 – NFR-08 |
| The operator cannot control or check the data | FR-42 – FR-48 |

## 7. Changes from the Previous Version
- **Removed:** booking of specific spaces; license plate recognition at the gates and entry "mode A"; storage of plates; simulated barrier; problem-session queue; test-mode-only payments; gas stations and EV chargers on the map; the 30-second freshness rule.
- **Added:** a camera above each space; a gate camera that counts crossings with direction; the free-space counter; the count guarantee and guarantee-violation report; reconciliation every 10 seconds with a tolerance of 2; real payments; counter correction by the operator; account without name, plate or trip history.
- **Changed:** freshness limit 10 seconds (cameras are read about once per second); entry is always a mark in the app.

## 8. Open Items
- Payment provider and the partner's merchant agreement (real payments need it).
- Tariff and rounding rule (Section 3.6) to be confirmed with the partner.
- Space camera model and mounting (15–30 cameras) to be agreed with the partner.
- Reconciliation skip threshold (FR-33) and correction expiry (FR-45) are proposals.
- Accuracy targets in NFR-01 and NFR-03 and the threshold in FR-36 must stay equal to the verification plan.
- NFR-07 depends on the hosting decision confirmed with the supervisor.
