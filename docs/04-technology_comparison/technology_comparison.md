# Technology Comparison

## 1. Purpose and Method
This document compares the alternatives for the key technical decisions of the project and justifies the choice for the pilot. Each decision is evaluated against the requirements in `docs/05-requirements/requirements.md`, mainly: showing each space's state with a data-freshness indicator, handling unknown states, keeping a free-space counter that can back a guarantee, routing to the nearest free space, charging for parking time without handling card data, storing as little personal data as possible, running on a single site, and operating with a team of two people.

**Evaluation basis:** the assessments below are reasoned from the project requirements and the published characteristics of each approach. They are not benchmarks. Accuracy and performance must be measured during the pilot (see `docs/08-verification_plan/vreification_plan.md`).

## 2. Decision 1: How space occupancy is detected

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Per-space classification from overhead cameras | A camera above each space; the space region is cropped from its frame and classified as occupied or free | Matches the requirement to report status per space; an overhead view is expected to reduce occlusion by neighbouring cars; public datasets (PKLot, CNRPark+EXT) use the per-space format, so models can be tested on them first | Many cameras to install; needs calibrated space regions; must be redone if a camera moves | **Chosen for the pilot.** Fits the final concept: cameras above each space |
| B. Object detection of vehicles, then matching to spaces | A detector finds cars in the whole image; each detection is matched to a space | Less dependent on exact space outlines; can handle some camera shifts | Matching errors when cars overlap or park at an angle; more complex to build and evaluate | Second option if A fails under snow or shifted cameras |
| C. Counting entries and exits | Count vehicles passing a gate and subtract from capacity | No image processing of individual spaces; reacts at the gate | Errors accumulate over time (missed or repeated events); does not show which space is free | Not used for per-space states; used for the free-space counter (Decision 2) |

**Decision:** Option A, with a temporal smoothing step so a single unreliable frame does not change the status. Option B is kept as a fallback if per-space accuracy is too low in winter conditions.

**Known risk:** PKLot authors state that the dataset contains no night images, and public datasets mostly use oblique views rather than overhead ones, so public data does not cover winter nights in Astana or our camera angle. Local images must be collected to validate the model.

## 3. Decision 2: How the free-space counter is kept

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Gate counter reconciled with the space cameras | The gate camera adds and removes cars; every 10 s the counter is compared with the number of free spaces seen by the cameras and corrected if the difference is more than 2 | Reacts as soon as a car crosses the gate, before it parks, so two drivers entering one after the other do not both count on the last space; counting errors cannot add up for long | Two sources to keep consistent; the tolerance must be tuned | **Chosen.** This is the final concept |
| B. Camera free count only | The number of free spaces is the number of spaces the cameras see as free | One source, simple | A car that has entered but not parked is not counted yet, so the last space could be promised twice; *Unknown* spaces make the count uncertain | Not chosen as the counter; used as the reference for reconciliation |
| C. Gate counter only | Entries and exits only, no comparison with the cameras | Simple | Missed or doubled events add up; nothing corrects them | Not chosen |

**Decision:** Option A. *Unknown* spaces are not counted as free in the comparison, so reconciliation can only lower the counter when cameras are unsure, which is the safe direction for the guarantee.

## 4. Decision 3: How the gate counts vehicles

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Line crossing with direction from the gate camera video | Vehicles are detected and tracked; an event is created only when a vehicle fully crosses a virtual line; the side it came from gives entry or exit | One camera, no road works; turn-backs before the line are ignored; processes no personal data | Accuracy depends on light, the camera angle and cars following closely; must be tuned on site | **Chosen** |
| B. Inductive loops or light barriers at the gate | Sensors in the road or at the gate detect a vehicle; two sensors give direction | Reliable detection; little processing | Needs road works and installation by the partner; harder to change during the pilot | Fallback if A is not accurate enough |
| C. License plate recognition at entry and exit | A camera reads plates; entries and exits are matched by plate | Gives direction and identity | Processes personal data (plates); accuracy for Kazakhstan plates is not proven by public benchmarks (literature review, Section 2.6); the concept does not store car numbers | Not chosen |

**Decision:** Option A, processed on the edge device together with the space cameras (Decision 5). The gate camera's health is reported in every heartbeat; without it the counter is shown as unknown and no guarantees are given.

## 5. Decision 4: Model type for space classification

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Classical image features with a simple classifier (e.g., histogram features + SVM) | Hand-designed features and a conventional classifier | Fast, small, easy to explain in the report; a useful baseline | Usually less robust to lighting and snow changes | **Used as the baseline** for comparison |
| B. Small convolutional neural network (CNN) trained on the local images | A compact CNN trained on space crops | Learns lighting and weather robustness from data; runs on modest hardware | Needs enough labeled local images; training takes time | **Chosen as the main model**, trained on local data |
| C. Large pre-trained network used as is | A general-purpose vision model applied without retraining | Little training effort | Heavier hardware; not tuned for the fixed camera view; harder to run locally | Not chosen for the pilot |

**Decision:** compare B against the A baseline, using the same train/test split. The split must separate images by day and by camera, not randomly, to avoid near-duplicate frames inflating the results.

## 6. Decision 5: Where processing runs

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Cloud processing | Camera images are sent to a server that runs the models | Simple to update the models; more computing power | Sends images off site; depends on internet connection; more personal-data handling to justify; heavy traffic from 15–30 cameras | Less suitable: adds data-transfer and compliance questions |
| B. Local device at the site | A small computer near the cameras processes the space and gate images and sends only statuses and gate events | Images stay on site; works when internet is unstable; less data to store | Hardware to install and maintain; updates require a visit or remote access | **Chosen.** Reduces the amount of personal data transferred and matches the goal of showing status even with weak connectivity |
| C. Hybrid | Local detection, cloud for storage and the app | Balances the two above | Two components to build and maintain | Possible later; too much work for a two-person pilot |

**Decision:** local processing on one device at the site (a second device if one is not fast enough), which sends only space statuses, gate events and timestamps to the backend. The camera images are not stored by default.

## 7. Decision 6: Backend and data storage

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Relational database (PostgreSQL) | Tables for spaces, statuses, observations, the counter, sessions, payments, corrections, and logs | Strong consistency; transactions for the guarantee and payments; easy to query history and logs; well known | Requires schema design | **Chosen.** Sessions, payments and the audit log need clear relationships and transactions |
| B. Document database (e.g., MongoDB) | Flexible JSON-like records | Flexible schema | Weaker for the structured audit trail and payment consistency; less useful for reporting | Not chosen |
| C. Time-series database (e.g., InfluxDB) | Optimized for timestamped readings | Efficient for large volumes of sensor readings | Adds a second database; the pilot volume is small | Not needed at pilot scale |

**Decision:** PostgreSQL. The system stores drivers' phone numbers (as a keyed hash), which are personal data. The Republic of Kazakhstan law on personal data requires databases containing personal data to be stored in Kazakhstan, so the server must be hosted there; the provider is confirmed with the supervisor.

## 8. Decision 7: How the apps receive status updates

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Polling a REST API | The app requests the status at fixed intervals | Simple; standard | Status can lag; wastes battery and bandwidth if the interval is short | Acceptable baseline |
| B. Push updates (WebSocket or server push notifications) | The server sends a change as soon as it happens | Shows changes quickly; the route can be recomputed at once; can notify about staleness | More complex to build and keep alive | **Chosen for live status and the counter**, with REST used for loading the map, the layout and history |
| C. Manual refresh only | The user pulls to refresh | Simplest | Users see outdated data without knowing it | Not suitable, since freshness is a core requirement |

**Decision:** REST for initial data and history, WebSocket for live updates of space states and the counter. The app marks a status as *unknown* when no update has arrived within the freshness limit, which is a rule the backend also enforces.

## 9. Decision 8: Mobile platform

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Native Android (Kotlin) | Android-only app | Full platform access; one platform to build | Excludes iOS users | Possible if the pilot users are mostly Android |
| B. Native iOS (Swift) | iOS-only app | Full platform access | Excludes Android users | Only if the pilot site confirms iOS-only users |
| C. Cross-platform (React Native or Flutter) | One codebase for both platforms | Covers both platforms with one team of two | Some platform features need extra work; learning curve | **Chosen**, to reach both platforms with limited time |

**Decision:** cross-platform (React Native or Flutter). The final choice between the two is made by the team based on the framework each member already knows. Record the choice and reason in this document before development starts.

## 10. Decision 9: Operator interface

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Separate web application | Browser-based panel for operators | Works on any computer; no installation | Needs its own build and hosting | **Chosen** |
| B. Admin screens inside the mobile app | Operators use the same app | One codebase | Poor fit for editing a scheme or reviewing logs; mixes roles | Not chosen |

## 11. Decision 10: Driver sign-in

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Phone number and one-time SMS code | The driver enters a phone number and a code sent by SMS | No password to remember or protect; the phone is the only personal data needed | Costs per SMS; depends on an SMS provider; codes must be protected against abuse | **Chosen.** This is the final concept |
| B. No account, session tied to the device | The app keeps an anonymous device identifier | No personal data at all | A reinstalled or lost app loses the open session; repeated abuse cannot be limited | Not chosen |
| C. Email and password, or social login | Classic account | Familiar | More personal data; passwords to protect; social login shares data with third parties | Not chosen |

**Decision:** Option A. The phone number is stored only as a keyed hash; no name, car number or trip history is stored.

## 12. Decision 11: Payment integration

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Provider's hosted payment page | The backend creates a payment; the app opens the provider's page; the provider confirms by a signed callback to the backend | Card data never reaches the app or the backend; smallest compliance burden | The driver leaves the app screen for the payment page | **Chosen** |
| B. Card form inside the app with the provider's SDK | Card details entered in the app and turned into a token by the SDK | Smoother experience | Card data passes through the app; more security and compliance work | Not chosen for the pilot |
| C. Own card processing and storage | The system handles cards itself | Full control | Requires card industry (PCI DSS) certification; far beyond the project | Not suitable |

**Decision:** Option A. The provider is chosen with the partner, who sets the tariff and holds the merchant contract. The provider must accept cards issued in Kazakhstan, charge in tenge, offer a test mode, and sign its callbacks.

## 13. Decision 12: Route to the nearest free space

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Shortest path on a lane graph, computed in the app | The layout includes a small graph of drive lanes; the app finds the free space with the shortest lane distance from the entrance | Correct along lanes and one-way directions; re-routes at once on a live change | The administrator must draw the lane graph | **Chosen** |
| B. Straight-line distance from the entrance | Pick the free space closest in a straight line | No graph needed | Can pick a space that is close but long to drive to | Not chosen |
| C. Same algorithm on the server | The app asks the server for a route | Logic in one place | One more request on every change; no route when the network is lost | Not chosen |

**Decision:** Option A. The route starts at the entrance, because the driver's position inside a covered lot is not known. Only *Free* spaces are candidates; *Unknown* spaces are never chosen.

## 14. Decision 13: Map provider (open)
The map shows one marker, so map features hardly matter. The options are 2GIS, Yandex Maps, and an OpenStreetMap-based map. The choice depends on the licence terms and cost for a mobile app, which must be checked before development.

## 15. Summary of Choices

| Decision | Choice | Requirement it supports |
|---|---|---|
| Occupancy detection | Per-space classification from overhead cameras | Status per space |
| Free-space counter | Gate counter reconciled with the cameras every 10 s | Guarantee, reconciliation |
| Gate counting | Line crossing with direction from the gate camera | Counter without plate data |
| Model | Small CNN, baseline classical model | Accuracy under local conditions |
| Processing location | Local device at the site | Limited personal data; works with weak internet |
| Database | PostgreSQL, hosted in Kazakhstan | Sessions, payments, audit log |
| Live updates | WebSocket + REST | Freshness indicator, re-routing |
| Mobile | Cross-platform | Both platforms with a two-person team |
| Operator panel | Web app | Corrections, closures, reports |
| Driver sign-in | Phone number and SMS code | Minimal personal data |
| Payment | Provider's hosted page with signed callback | No card data in the system |
| Route | Lane graph in the app | Nearest free space along lanes |
| Map | Open | One marker on the map |

## 16. Open Risks
- Per-space accuracy may drop under snow or at night; fallback is object detection (Option B in Decision 1).
- Gate counting may be less accurate than needed with cars following closely; fallback is loops or light barriers (Option B in Decision 3).
- Camera installation above every space and permission to process the images must be agreed with the partner before development.
- Real payments depend on the provider's onboarding through the partner; until then only the test mode is available.
- Server location must be confirmed against Kazakhstani personal-data rules with the supervisor.
- The baseline and CNN comparison depends on enough labeled local images, which must be collected during the pilot.
