# Technology Comparison

## 1. Purpose and Method
This document compares the alternatives for the key technical decisions of the project and justifies the choice for the pilot. Each decision is evaluated against the requirements in `docs/05-requirements/requirements.md`, mainly: showing each space's status with its source and time, handling unknown states, keeping a free-space counter with a count guarantee, routing to the nearest free space, taking real payments without double charge or card data, storing no name, plate or trip history, and operating with a team of two people.

**Evaluation basis:** the assessments below are reasoned from the project requirements and the published characteristics of each approach. They are not benchmarks. Accuracy and performance must be measured during the pilot (see `docs/08-verification_plan/vreification_plan.md`).

## 2. Decision 1: How occupancy is sensed

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. One existing CCTV camera for many spaces | Each space is cropped from an oblique view and classified | No new hardware | Neighbouring cars occlude spaces; one moved camera breaks every space; spaces far from the camera are small | Not chosen |
| B. One camera above each space | A low-cost camera looks down on one space; its image is classified | No occlusion; simple, stable model input; a failed camera affects one space; matches "camera above each space" in the concept | 15–30 cameras to buy, mount, power and maintain | **Chosen for the pilot** |
| C. Ground sensors (magnetic, ultrasonic) | A sensor in or above each space | Mature, low power | Installation into the surface; snow removal can damage them; no image to check errors | Not chosen |
| D. Counting entries and exits only | Count cars at the gate and subtract from capacity | Cheap, one camera | Errors accumulate; does not show which space is free | **Used together with B** as the counter (Decision 9), never alone |

**Decision:** Option B, with temporal smoothing (3 equal readings) and a confidence threshold below which the state is Unknown.

**Known risk:** public datasets (PKLot, CNRPark+EXT) use oblique views and contain no snow or real night; local images must be collected to validate the model.

## 3. Decision 2: Model type for classification

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Classical image features with a simple classifier (e.g., histogram features + SVM) | Hand-designed features and a conventional classifier | Fast, small, easy to explain in the report; a useful baseline | Usually less robust to lighting and snow changes | **Used as the baseline** for comparison |
| B. Small convolutional neural network (CNN) trained on the local images | A compact CNN trained on top-down space images | Learns lighting and weather robustness from data; runs on modest hardware | Needs enough labeled local images; training takes time | **Chosen as the main model**, trained on local data |
| C. Large pre-trained network used as is | A general-purpose vision model applied without retraining | Little training effort | Heavier hardware; not tuned for the fixed camera view; harder to run locally | Not chosen for the pilot |

**Decision:** compare B against the A baseline, using the same train/test split. The split must separate images by day and by camera, not randomly, to avoid near-duplicate frames inflating the results.

## 4. Decision 3: Where processing runs

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Cloud processing | Camera images are sent to a server that runs the model | Simple to update the model; more computing power | Sends images off site; depends on internet connection; more personal-data handling to justify | Less suitable: adds data-transfer and compliance questions |
| B. Local device at the site | A small computer near the cameras processes images and sends only space states and gate crossings | Images stay on site; works when internet is unstable; less data to store | Hardware to install and maintain; updates require a visit or remote access | **Chosen.** Reduces the amount of personal data transferred and matches the goal of showing status even with weak connectivity |
| C. Hybrid | Local detection, cloud for storage and the app | Balances the two above | Two components to build and maintain | Possible later; too much work for a two-person pilot |

**Decision:** local processing on one device at the site, which sends only space states, gate crossings (direction and time) and timestamps to the backend. Camera images are never stored.

## 5. Decision 4: Backend and data storage

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Relational database (PostgreSQL) | Tables for spaces, statuses, observations, operator corrections, and logs | Strong consistency; easy to query history and correction logs; well known | Requires schema design | **Chosen.** Operator corrections and the audit log need clear relationships |
| B. Document database (e.g., MongoDB) | Flexible JSON-like records | Flexible schema | Weaker for the structured audit trail; less useful for reporting | Not chosen |
| C. Time-series database (e.g., InfluxDB) | Optimized for timestamped readings | Efficient for large volumes of sensor readings | Adds a second database; the pilot volume is small | Not needed at pilot scale |

**Decision:** PostgreSQL. Storage location must comply with the Republic of Kazakhstan law on personal data, which requires databases containing personal data to be stored in Kazakhstan. Phone numbers and open parking sessions are personal data (names and plates are not collected), so the server location should be chosen with this rule in mind and confirmed with the supervisor.

## 6. Decision 5: How the mobile app receives status updates

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Polling a REST API | The app requests the status at fixed intervals | Simple; standard | Status can lag; wastes battery and bandwidth if the interval is short | Acceptable baseline |
| B. Push updates (WebSocket or server push notifications) | The server sends a change as soon as it happens | Shows changes quickly; can notify about staleness | More complex to build and keep alive | **Chosen for live status**, with REST used for loading the map and history |
| C. Manual refresh only | The user pulls to refresh | Simplest | Users see outdated data without knowing it | Not suitable, since freshness is a core requirement |

**Decision:** REST for initial data and actions, WebSocket for live updates. The app marks a status as *unknown* when no update has arrived within 10 seconds, a rule the backend also enforces.

## 7. Decision 6: Mobile platform

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Native Android (Kotlin) | Android-only app | Full platform access; one platform to build | Excludes iOS users | Possible if the pilot users are mostly Android |
| B. Native iOS (Swift) | iOS-only app | Full platform access | Excludes Android users | Only if the pilot site confirms iOS-only users |
| C. Cross-platform (React Native or Flutter) | One codebase for both platforms | Covers both platforms with one team of two | Some platform features need extra work; learning curve | **Chosen**, to reach both platforms with limited time |

**Decision:** cross-platform (React Native or Flutter). The final choice between the two is made by the team based on the framework each member already knows. Record the choice and reason in this document before development starts.

## 8. Decision 7: Operator interface

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Separate web application | Browser-based panel for operators | Works on any computer; no installation | Needs its own build and hosting | **Chosen** |
| B. Admin screens inside the mobile app | Operators use the same app | One codebase | Poor fit for editing a schema or reviewing logs; mixes roles | Not chosen |

## 9. Decision 8: How entry and exit are recorded

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. License plate recognition at the gate | The plate is read at entry and exit; the session opens and closes automatically | No action from the driver | Plates are personal data; recognition fails at night, in snow, with dirty plates; the concept forbids storing plates | Not chosen |
| B. Marks in the app | The driver taps "I have entered" and "I am leaving"; position is checked (200 m) | No identification; no extra data; same flow at any site | The driver can forget; times depend on the driver | **Chosen**; the gate camera's crossing is used only to confirm the guarantee |
| C. Partner's existing access system | Read entry and exit events from the partner's system | Accurate if it exists | Vendor API may not exist; identifies cars | Not chosen |

**Decision:** entry and exit are marks in the app. The time between them is the billed time. An entry mark is linked to the nearest gate crossing to decide whether the entry was guaranteed.

## 10. Decision 9: How the free-space counter is kept

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Count from space cameras only | Free = number of Free spaces | No drift | Does not see cars that have entered but not parked; a guarantee based on it can be broken | Not chosen alone |
| B. Gate counter only | Counter changes on each crossing | Sees cars in transit; one camera | Missed or double crossings accumulate | Not chosen alone |
| C. Gate counter reconciled with the space cameras | Counter from the gate; every 10 s compared with the cameras; difference > 2 → set to the camera value and logged | Sees cars in transit and does not drift; discrepancies become a data-quality signal | Two sources to calibrate; tolerance must be tuned | **Chosen** |

**Gate counting method:** a small pretrained vehicle detector (proposed: YOLO-nano class) and a tracker (proposed: ByteTrack or SORT) on the edge device; a crossing is counted only when a track crosses the virtual line, and the side it came from gives the direction. Alternatives considered: a simple background-subtraction line counter (cheaper, but confuses headlights and snow) and a hardware loop detector (accurate, but needs road works).

## 11. Decision 10: Payment provider

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Local payment gateway (e.g., Freedom Pay, CloudPayments, ioka; to be confirmed) | Hosted payment page, signed webhook, sandbox | Cards and local methods in tenge; card data stays with the provider; sandbox for tests | Merchant agreement needed for real payments | **Chosen**; the partner business center is the merchant |
| B. Kaspi Pay / Kaspi QR | Payment in the Kaspi app | Most popular payment method in Kazakhstan | Merchant agreement; integration access to be checked | Added if the partner already has it |
| C. Own payment simulator | A fake provider inside the system | No external dependency | Not a real payment | Used only in automated tests |

**Decision:** one provider behind a Payments module, with **real payments** in the pilot and the sandbox in development and tests. Every attempt has an idempotency key; the session becomes Paid only from a signed webhook, so it is never charged twice. Card data never touches our system.

## 12. Decision 11: Map and routing

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. 2GIS (mobile SDK and APIs) | Map and routing | Most detailed data for Kazakhstani cities; familiar to local drivers | API keys and usage terms | **Chosen** |
| B. Yandex Maps | Map and routing | Good coverage | Terms | Alternative |
| C. Google Maps | Map and routing | Mature SDK | Weaker local data in Astana | Not chosen |

**Decision:** 2GIS on the client, with one point (the pilot parking). The route goes to the parking entrance; inside, the path to the target space is drawn on our own schematic.

## 13. Decision 12: Driver identification

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. No accounts | Anonymous app | No personal data | Cannot keep a session and its payment across app restarts | Kept for the map, schematic and route |
| B. Phone number with an SMS code | Sign in when a session is needed | Usual in Kazakhstan; no password | SMS cost; phone is personal data | **Chosen**, with no name, plate or trip history |
| C. Account with name, plate and history | Classic profile | Convenience features | Collects data the service does not need | Not chosen |

**Decision:** browsing is anonymous; sign-in by phone and SMS code is needed only for a session and payment. After payment the session is unlinked from the account.

## 14. Summary of Choices

| Decision | Choice | Requirement it supports |
|---|---|---|
| Occupancy sensing | One camera above each space | Status per space |
| Model | Small CNN, SVM baseline | Accuracy under local conditions |
| Processing location | Edge device at the site | No images leave the site; works with weak internet |
| Database | PostgreSQL | Counter, sessions, payments, action log |
| Live updates | WebSocket + REST | Source and time; Unknown after 10 s |
| Mobile | Cross-platform | Both platforms with a two-person team |
| Operator panel | Web app | Closures, corrections, log, report |
| Entry and exit | Marks in the app | No identification of the car |
| Free-space counter | Gate counter reconciled with cameras every 10 s | Count guarantee without drift |
| Payment | Local gateway, real payments, idempotent, webhook-confirmed | No double charge, no card data |
| Map and routing | 2GIS | Map with one point, route to the entrance |
| Driver identity | Phone + SMS, nothing else | Minimal personal data |

## 15. Open Risks
- Cost and mounting of 15–30 space cameras must be agreed with the partner.
- Snow on the lens and night light may lower accuracy; low confidence becomes Unknown.
- Gate counting at night and with two cars close together is unknown until measured; reconciliation limits the damage.
- Real payments require the partner's merchant agreement before the pilot.
- Server location must be confirmed against Kazakhstani personal-data rules with the supervisor.
- 2GIS API keys and terms must be confirmed for the pilot.
