# Requirements Specification

## 1. Purpose and Scope
This document lists the functional and non-functional requirements for the pilot version of the system: smart parking for one parking lot (15–30 spaces) of a business center in Astana. The driver sees the lot on a map, opens its scheme with the state of each space, follows a route to the nearest free space, marks entry in the app, and pays on exit through an external payment provider. Each requirement has a priority and an acceptance criterion that can be verified.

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
| Free | The latest valid observation shows the space is empty |
| Occupied | The latest valid observation shows a vehicle in the space |
| Temporarily unavailable | Closed by the operator (snow, repair, or other reason) |
| Unknown | The camera is not sure, cannot see the space, or there is no valid observation within the freshness limit |

**Freshness limit:** 10 seconds (proposed). Spaces are classified about once per second and every space is reported to the backend at least every 5 seconds, so the limit allows one missed report before a space is marked *Unknown*. The last known value must never be shown as current.

### 3.2 Counter
- **Usable capacity:** the number of spaces that are not *Temporarily unavailable*.
- **Counter:** the number of occupied and free spaces kept from gate events. An entry crossing adds one occupied space; an exit crossing removes one. Free = usable capacity − occupied.
- **Camera free count:** the number of spaces whose displayed state is *Free*. *Unknown* spaces are not counted as free.
- **Guarantee:** a promise to a driver who marks entry while the counter shows at least one free space that a free space will be available. It covers the number of spaces, not a specific space.
- **Reconciliation:** a comparison of the counter's free value with the camera free count every 10 seconds.

### 3.3 Parking session
A session starts when the driver marks entry and ends when the payment provider confirms payment. Parking time runs from the entry mark to the exit request and is charged at the parking's tariff (rate and rounding rule set by the partner).

## 4. Functional Requirements

### 4.1 Driver account

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-01 | The driver signs in with a phone number and a one-time code sent by SMS. Sign-in is needed for entry, exit and payment; the map and scheme can be viewed without it | M | A correct code entered within 5 minutes signs the driver in; a wrong or expired code is rejected; after 5 wrong attempts the code is invalidated |
| FR-02 | Before the first sign-in the driver gives consent to the processing of the phone number | M | Sign-in is impossible without consent; the time of consent is recorded |
| FR-03 | The system does not ask for or store the driver's name or car number | M | Inspection of the database schema, the API and the logs after a test day finds no such fields or values |
| FR-04 | The driver can delete the account | S | After deletion no record contains the old phone number; signing in with the same number creates a new, empty account |

### 4.2 Map and parking scheme

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-05 | The app shows a map with one marker, the pilot parking, with the number of free spaces from the counter and its update time | M | The marker is at the correct location; the number matches the backend |
| FR-06 | Opening the marker shows the scheme of the parking with each space and its state | M | For a test layout of 15–30 spaces, every space is displayed with one of the four states, and the states match the backend data |
| FR-07 | Each state is visually distinct, not by color only | M | A tester identifies the four states correctly in at least 9 out of 10 trials |
| FR-08 | The app shows the source (camera, operator, system) and the time of the last update for each space and for the whole parking | M | Source and time are visible on the scheme and for a selected space; they update when new data arrives |
| FR-09 | The app shows *Unknown* instead of the last known state when data is stale | M | With a space camera disconnected, the affected spaces show *Unknown* no later than 12 s after the last valid observation (10 s limit plus delivery) |
| FR-10 | The app shows a warning when the whole parking is in the *Unknown* state | M | The warning appears when all spaces are *Unknown*; it disappears when data returns |
| FR-11 | The app updates states and the counter without a manual refresh | M | A change on the backend appears in the app within 5 seconds in 95% of test changes under normal network conditions |
| FR-12 | The app shows the reason for a temporary closure, if the operator entered one | S | Reason text is shown for closures that have one |
| FR-13 | When the network is briefly lost, the app shows the last data with its timestamp and the *Unknown* state for stale items | S | With the network off for 1 minute, the app shows the timestamp and does not present old data as current |

### 4.3 Route

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-14 | The app selects the nearest *Free* space, measured along the drive lanes from the entrance, and draws the route to it on the scheme | M | On 10 test combinations of layout states, the selected space is the one with the shortest lane distance; an occupied, unavailable or unknown space is never selected |
| FR-15 | If the target space stops being *Free*, the app selects the next nearest free space, redraws the route and tells the driver | M | The new route appears within 5 seconds of the change |
| FR-16 | If no space is *Free*, the app says so and shows no route | M | With no free spaces on the test layout, no route is drawn and a message is shown |

### 4.4 Entry, exit and payment

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-17 | The signed-in driver marks entry in the app; the system records the entry time and opens a parking session | M | The entry time is stored to the second and shown in the app |
| FR-18 | At the entry mark the app tells the driver whether a free space is guaranteed | M | With a positive counter the app shows "guaranteed"; with zero free spaces or an unavailable counter it shows "not guaranteed" with the reason |
| FR-19 | A driver has at most one open session | S | A second entry mark while a session is open is rejected with a message |
| FR-20 | When the driver requests exit, the app shows the time parked and the amount at the parking's tariff before payment | M | For a set of test durations, the amount equals the calculation from the tariff table |
| FR-21 | The driver pays in the app through the external payment provider; the session closes only after the provider confirms the payment | M | In the provider's test mode, a successful payment closes the session; a declined or cancelled payment leaves it open and the driver can retry |
| FR-22 | The amount charged equals the amount shown to the driver | M | In all test payments, the amount in the provider's confirmation equals the amount shown |
| FR-23 | Card details are entered only on the provider's side; the system stores no card numbers or other card data | M | Inspection of the database, the API and the logs finds only the provider's payment ID, amount, status and times |
| FR-24 | The system keeps no trip history per driver: after payment the session is unlinked from the account | M | After a confirmed payment, no record links the account to the session; the app has no trip history screen |
| FR-25 | A driver with a guaranteed session can report that no free space was found; the report is logged and shown to the operator | S | The report appears in the operator panel within 5 seconds and in the action log |

### 4.5 Detection, counter and guarantee

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-26 | Cameras above each space determine its state about once per second | M | While the camera is connected, each space is classified at least every 2 seconds on the edge device and reported to the backend at least every 5 seconds |
| FR-27 | The system applies temporal smoothing so a single unreliable frame does not change the state | M | On a recorded test sequence with injected single-frame errors, the state does not change for errors shorter than 3 consecutive frames |
| FR-28 | When the model's confidence is below a threshold, the system reports *Unknown* instead of a guess | M | Frames with confidence below 0.85 result in *Unknown* for that space; the threshold is documented and tuned on the validation set |
| FR-29 | The system detects loss of view (camera moved, blocked, or image dark) and reports *Unknown* for the affected spaces | M | Covering a camera lens or moving the camera produces *Unknown* within 10 seconds |
| FR-30 | The gate camera counts a vehicle only when it crosses the entry or exit line; the direction of crossing decides entry or exit | M | A car that turns back before the line is not counted; a car that stops on the line is counted once; entry and exit are told apart (accuracy target in NFR-03) |
| FR-31 | The system keeps the counter of free and occupied spaces from gate events and closures; it never goes below zero or above usable capacity. If the gate camera is unavailable, the counter is shown as unknown | M | After a scripted sequence of entries, exits and closures the counter equals the expected values; with the gate camera disconnected, the app shows "free spaces unknown" within 12 seconds |
| FR-32 | A driver who marks entry while the counter shows at least one free space gets a guarantee. The system never gives more guarantees than the counter has free spaces, and gives none while the counter is unknown | M | With one free space and two simultaneous entry marks, exactly one driver is guaranteed; with zero free spaces no guarantee is given |
| FR-33 | Every 10 seconds the system compares the counter's free value with the camera free count; if they differ by more than 2, the counter is set to the camera value and a log entry records the time, both values and the difference | M | A counter shifted by 3 from the cameras is adjusted within 10 seconds and logged; a shift of 2 is not adjusted |
| FR-34 | When all spaces are *Unknown*, reconciliation is skipped and the skip is logged | M | With all space cameras disconnected, the counter is not changed by reconciliation and each skip is in the log |
| FR-35 | The system stores space state history with timestamps | S | History for any space can be retrieved for a chosen time range |
| FR-36 | The system does not store camera images from the space cameras or the gate camera by default | M | After a test day, no image files are present in the storage locations |

### 4.6 Operator panel

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| FR-37 | The operator logs in with an account; only operator and administrator accounts can use the panel | M | A driver account or an unauthenticated request cannot open the panel or call its API |
| FR-38 | The operator can mark a space or the whole parking as *Temporarily unavailable*, with a required reason | M | Saving without a reason is rejected; the change appears in the app within 5 seconds and the usable capacity of the counter is reduced |
| FR-39 | The operator can remove a temporary closure | M | After removal, the space returns to its detected state within 5 seconds and the usable capacity is restored |
| FR-40 | The operator can correct a detected space state manually, with a required reason | M | The correction is shown in the app; the original detected value is kept in the log |
| FR-41 | The operator can correct the counter manually, with a required reason | S | Saving without a reason is rejected; the new value is used at once and logged with the old value |
| FR-42 | The system keeps a log of all manual actions and automatic counter adjustments: who (or "system"), when, what, before and after, and why | M | Every manual action and every reconciliation adjustment creates a log entry; entries cannot be edited or deleted through the interface |
| FR-43 | The operator sees on one screen the state of all spaces with timestamps, the counter, the last reconciliation, and the health of the cameras | M | The screen loads within 3 seconds and shows all listed items |
| FR-44 | The operator sees a data quality report for a chosen period: share of *Unknown* time, number of corrections, number and size of reconciliation adjustments, reconciliation skips, detection confidence summary, guarantees given, and "no free space" reports | M | The report is generated for any period of the pilot with the listed values |

## 5. Non-functional Requirements

| ID | Requirement | Priority | Acceptance criterion |
|---|---|---|---|
| NFR-01 | Per-space classification accuracy meets the targets below, measured on local images | M | Per-space accuracy at least 90% in daylight and at least 85% in snow conditions; false-free rate (occupied spaces shown as free) at most 5%. Targets must match `docs/08-verification_plan/vreification_plan.md` |
| NFR-02 | Status latency: time from a physical change to its display in the app | M | Median latency at most 3 seconds, measured on the pilot site |
| NFR-03 | Gate counting accuracy | M | At least 95% of crossings counted once and with the correct direction (proposed target), measured on recorded and live passes |
| NFR-04 | The edge device works without internet for at least 10 minutes and resumes sending when the connection returns | S | Interrupt the connection for 10 minutes; no observations or gate events are lost after reconnection |
| NFR-05 | Manual actions and counter adjustments are logged and the log is protected against change through the interface | M | See FR-42 |
| NFR-06 | Personal data is minimized: only the phone number is stored for the driver; camera images are not stored; license plates are not processed; card data never enters the system | M | Verified by inspection of storage and code; see FR-03, FR-23, FR-24, FR-36 |
| NFR-07 | Personal data processed by the system is stored on servers located in the Republic of Kazakhstan | M | Hosting location is documented and confirmed with the supervisor |
| NFR-08 | Payment security: payment by the provider's hosted page; the amount is set by the server; the session is closed only by the provider's callback, whose signature is checked | M | A forged callback with a wrong signature is rejected; changing the amount on the client has no effect |
| NFR-09 | SMS sign-in is protected against abuse | M | A code is valid for 5 minutes and allows 5 attempts; no more than 3 codes per phone number per hour (proposed limits) |
| NFR-10 | The driver app runs on both Android and iOS | M | Installed and tested on at least one Android and one iOS device |
| NFR-11 | The app is usable on screens from 5.0 inches (about 360 px width) | S | Layout checked on two screen sizes without overlapping elements |
| NFR-12 | Access to operator functions requires authentication; operator sessions expire after 15 minutes of inactivity | M | Session expires after 15 minutes; unauthenticated requests are rejected |
| NFR-13 | Service availability during the pilot | S | Available for at least 95% of pilot hours, measured from logs |
| NFR-14 | The interface is in Russian and English | C | Both languages available for all driver screens |

## 6. Traceability to the Problem

| Problem element (from proposal) | Requirements |
|---|---|
| Drivers cannot tell whether a space is usable | FR-05, FR-06, FR-07, FR-08, FR-09 |
| Outdated information is shown as current | FR-08, FR-09, FR-10, FR-11, FR-13, FR-28, FR-29 |
| Drivers circle the lot looking for a free space | FR-14, FR-15, FR-16 |
| No certainty that there will be a space on entry | FR-18, FR-25, FR-30, FR-31, FR-32, FR-33, FR-34 |
| Paying for parking on exit | FR-17, FR-20, FR-21, FR-22 |
| Personal and card data must be protected | FR-01, FR-02, FR-03, FR-04, FR-23, FR-24, NFR-06, NFR-07, NFR-08, NFR-09 |
| Operators lack control over closures and corrections | FR-37, FR-38, FR-39, FR-40, FR-41, FR-42, FR-43 |
| Winter conditions change usable capacity | FR-38, FR-12, NFR-01 |
| Data quality is not measured | FR-33, FR-35, FR-44 |

## 7. Open Items
- The values above are proposed defaults. Confirm them with the first measurements on site, and adjust if the cameras' real update rate or accuracy differs. This applies in particular to the 10-second freshness limit, the 0.85 confidence threshold and the 95% gate counting target.
- The accuracy targets in NFR-01 and the confidence threshold in FR-28 must be the same as in the verification plan.
- The tariff (rate, rounding rule, any free minutes) is set by the partner.
- What a driver receives when a guarantee fails (FR-25), for example a free exit, is agreed with the partner.
- Rules for drivers who leave without paying or forget to mark entry are agreed with the partner; without a barrier the system cannot enforce them.
- The fiscal receipt for a payment: provided by the payment provider or by the partner's cash register, to be confirmed.
- When many spaces are *Unknown*, the camera free count is lower than the real number and reconciliation lowers the counter. This errs on the safe side for the guarantee but may refuse guarantees unnecessarily; it is measured in the pilot.
- The platform choice for NFR-10 follows the team decision recorded in the technology comparison.
- NFR-07 depends on the hosting decision confirmed with the supervisor.
