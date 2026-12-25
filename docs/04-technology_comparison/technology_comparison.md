# Technology Comparison

## 1. Purpose and Method
This document compares the alternatives for the key technical decisions of the project and justifies the choice for the pilot. Each decision is evaluated against the requirements in `docs/05-requirements/requirements.md`, mainly: showing parking space status with a data-freshness indicator, handling unknown states, routing to the nearest free space, recording entry and exit, taking payment in test mode without double charge, running on a single site with a limited camera view, and operating with a team of two people.

**Evaluation basis:** the assessments below are reasoned from the project requirements and the published characteristics of each approach. They are not benchmarks. Accuracy and performance must be measured during the pilot (see `docs/08-verification_plan/vreification_plan.md`).

## 2. Decision 1: How occupancy is detected from images

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Per-space classification | Each marked space is cropped from the image and classified as occupied or free | Matches the requirement to report status per space; public datasets (PKLot, CNRPark+EXT) use this format, so models can be tested on them first | Needs fixed camera position and calibrated space regions; must be redone if the camera moves | **Chosen for the pilot.** Fits a fixed camera and one site |
| B. Object detection of vehicles, then matching to spaces | A detector finds cars in the whole image; each detection is matched to a space | Less dependent on exact space outlines; can handle some camera shifts | Matching errors when cars overlap or park at an angle; more complex to build and evaluate | Second option if A fails under snow or shifted cameras |
| C. Counting entries and exits | Count vehicles passing a gate and subtract from capacity | No image processing of individual spaces; simple logic | Errors accumulate over time (missed or repeated events); does not show which space is free | Not suitable as the main method; can serve only as a consistency check |

**Decision:** Option A, with a temporal smoothing step so a single unreliable frame does not change the status. Option B is kept as a fallback if per-space accuracy is too low in winter conditions.

**Known risk:** PKLot authors state that the dataset contains no night images, so public data does not cover winter nights in Astana. Local images must be collected to validate the model.

## 3. Decision 2: Model type for classification

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Classical image features with a simple classifier (e.g., histogram features + SVM) | Hand-designed features and a conventional classifier | Fast, small, easy to explain in the report; a useful baseline | Usually less robust to lighting and snow changes | **Used as the baseline** for comparison |
| B. Small convolutional neural network (CNN) trained on the local images | A compact CNN trained on space crops | Learns lighting and weather robustness from data; runs on modest hardware | Needs enough labeled local images; training takes time | **Chosen as the main model**, trained on local data |
| C. Large pre-trained network used as is | A general-purpose vision model applied without retraining | Little training effort | Heavier hardware; not tuned for the fixed camera view; harder to run locally | Not chosen for the pilot |

**Decision:** compare B against the A baseline, using the same train/test split. The split must separate images by day and by camera, not randomly, to avoid near-duplicate frames inflating the results.

## 4. Decision 3: Where processing runs

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Cloud processing | Camera images are sent to a server that runs the model | Simple to update the model; more computing power | Sends images off site; depends on internet connection; more personal-data handling to justify | Less suitable: adds data-transfer and compliance questions |
| B. Local device at the site | A small computer near the camera processes images and sends only statuses (and plate text in entry mode A) | Images stay on site; works when internet is unstable; less data to store | Hardware to install and maintain; updates require a visit or remote access | **Chosen.** Reduces the amount of personal data transferred and matches the goal of showing status even with weak connectivity |
| C. Hybrid | Local detection, cloud for storage and the app | Balances the two above | Two components to build and maintain | Possible later; too much work for a two-person pilot |

**Decision:** local processing on one device at the site, which sends only space statuses, plate text (mode A) and timestamps to the backend. The camera images are not stored by default.

## 5. Decision 4: Backend and data storage

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Relational database (PostgreSQL) | Tables for spaces, statuses, observations, operator corrections, and logs | Strong consistency; easy to query history and correction logs; well known | Requires schema design | **Chosen.** Operator corrections and the audit log need clear relationships |
| B. Document database (e.g., MongoDB) | Flexible JSON-like records | Flexible schema | Weaker for the structured audit trail; less useful for reporting | Not chosen |
| C. Time-series database (e.g., InfluxDB) | Optimized for timestamped readings | Efficient for large volumes of sensor readings | Adds a second database; the pilot volume is small | Not needed at pilot scale |

**Decision:** PostgreSQL. Storage location must comply with the Republic of Kazakhstan law on personal data, which requires databases containing personal data to be stored in Kazakhstan. Phone numbers, license plates and parking sessions are personal data, so the server location should be chosen with this rule in mind and confirmed with the supervisor.

## 6. Decision 5: How the mobile app receives status updates

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Polling a REST API | The app requests the status at fixed intervals | Simple; standard | Status can lag; wastes battery and bandwidth if the interval is short | Acceptable baseline |
| B. Push updates (WebSocket or server push notifications) | The server sends a change as soon as it happens | Shows changes quickly; can notify about staleness | More complex to build and keep alive | **Chosen for live status**, with REST used for loading the map and history |
| C. Manual refresh only | The user pulls to refresh | Simplest | Users see outdated data without knowing it | Not suitable, since freshness is a core requirement |

**Decision:** REST for initial data and history, WebSocket for live updates. The app marks a status as *unknown* when no update has arrived within a set time, which is a rule the backend also enforces.

## 7. Decision 6: Mobile platform

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Native Android (Kotlin) | Android-only app | Full platform access; one platform to build | Excludes iOS users | Possible if the pilot users are mostly Android |
| B. Native iOS (Swift) | iOS-only app | Full platform access | Excludes Android users | Only if the pilot site confirms iOS-only users |
| C. Cross-platform (React Native or Flutter) | One codebase for both platforms | Covers both platforms with one team of two | Some platform features need extra work; learning curve | **Chosen**, to reach both platforms with limited time |

**Decision:** cross-platform, with **Flutter**. Chosen by the team and agreed with the supervisor in December 2026.

| | Flutter | React Native |
|---|---|---|
| One codebase for Android and iOS | Yes | Yes |
| Rendering | Own engine; the same look on both platforms | Native components; small differences between platforms |
| Language | Dart | JavaScript / TypeScript |
| What the pilot needs | WebSocket, maps, in-app browser for payment, localization (kk, ru) are covered by maintained packages | Same |

**Why Flutter:** the supervisor recommended it; one Dart codebase builds both the Android and the iOS app, which a team of two needs (NFR-08); the custom space schematic is drawn the same on both platforms; 2GIS publishes an official Flutter Mobile SDK ([docs](https://docs.2gis.com/en/flutter/sdk/overview), package `dgis_mobile_sdk_map` on pub.dev); it needs a 2GIS API key. The app lives in `mobile/` (architecture, Section 15).

## 8. Decision 7: Operator interface

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Separate web application | Browser-based panel for operators | Works on any computer; no installation | Needs its own build and hosting | **Chosen** |
| B. Admin screens inside the mobile app | Operators use the same app | One codebase | Poor fit for editing a schema or reviewing logs; mixes roles | Not chosen |

## 9. Decision 8: How entry and exit are recorded

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. License plate recognition at entry and exit cameras | The edge device reads the plate when the car passes; session opens and closes automatically | No action from the driver; matches how local access systems work | Needs gate cameras and partner permission; recognition fails at night, in snow, with dirty plates; plates are personal data | **Chosen when the partner allows gate cameras** |
| B. In-app check-in and check-out | The driver taps "I have entered" and "I am leaving"; position is checked | No extra cameras; no plate processing | Driver can forget; less reliable times | **Chosen as the fallback mode**; the same session logic serves both |
| C. Partner's existing access system | Read entry and exit events from the partner's system | Best accuracy if it exists | Depends on a vendor API that may not exist or be open | Considered if the partner already has one |

**Decision:** both A and B are supported as a setting of the parking (architecture AD-9). Plate recognition (A) uses an open-source ALPR model fine-tuned on Kazakhstani plates (proposed), running on the edge device; only plate text leaves the device. Failed reads go to the operator.

## 10. Decision 9: Payment provider (test mode)

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Local payment gateway with a test mode (e.g., Freedom Pay, CloudPayments, ioka; to be confirmed) | Hosted payment page, callback (webhook) with the result | Cards and local methods in tenge; documented test mode; card data stays with the provider | Merchant onboarding for real payments later | **Chosen**; provider confirmed by the team after checking its test mode and webhook |
| B. Kaspi Pay / Kaspi QR | Payment in the Kaspi app | Most popular payment method in Kazakhstan | Integration usually requires a merchant agreement; test mode access to be checked | Desired for production; considered if test access is available |
| C. Own payment simulator | A fake provider inside the system | No external dependency | Does not test the real integration | Used only in automated tests |

**Decision:** one provider behind a Payments module, used in test mode in the pilot. Every payment carries an idempotency key per session and the session becomes Paid only from a signed webhook (architecture AD-8), so a session is never charged twice. Card data never touches our system.

## 11. Decision 10: Map, routing, and places

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. 2GIS (mobile SDK and APIs) | Map, routing, places search | Most detailed data for Kazakhstani cities, including gas stations and EV chargers; familiar to local drivers | API keys and usage terms | **Chosen** |
| B. Yandex Maps | Map and routing | Good coverage, familiar | Fewer local POI details; terms | Alternative |
| C. Google Maps | Map and routing | Mature SDK | Weaker local data in Astana | Not chosen |

**Decision:** 2GIS on the client. The route goes to the parking entrance; inside the parking, the target space is shown on our own schematic. The backend does not store map data.

## 12. Decision 11: Driver identification

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. No accounts | Anonymous app | No personal data | Cannot link a session, plate and payment | Kept for the map, schematic and route |
| B. Phone number with an SMS code | Sign in when a session is needed | Usual in Kazakhstan; no password; links plate and payer | SMS cost; phone is personal data | **Chosen for sessions and payment** |
| C. Email and password | Classic account | No SMS cost | Less common for local mobile apps; password handling | Not chosen |

**Decision:** browsing is anonymous; sign-in by phone and SMS code is needed only for entry, session and payment. Consent is collected at sign-up.

## 13. Decision 12: Backend language

| Option | Description | Advantages | Disadvantages | Fit for the project |
|---|---|---|---|---|
| A. Go | Compiled language with an HTTP server in the standard library | One small program to deploy; many open WebSocket connections are cheap; types are checked before the start | Not the language of the edge device and ML; the API description is not generated from the code | **Chosen by the team** |
| B. Python with FastAPI | Web framework that generates the API description | Same language as edge and ML; quick to write | Needs an interpreter and packages on the server; many errors show only at run time | Good fit, not chosen |
| C. Node.js with NestJS | TypeScript framework | Same language as the operator web panel | One more runtime and many dependencies; a larger framework than the pilot needs | Not chosen |

**Decision:** Go. The load of one pilot site is small, so any of the three would be fast enough; speed is not the reason. The edge device keeps Python, because OpenCV and the training tools are used from it. It talks to the backend only through `POST /ingest`, so the two languages do not mix.

## 14. Summary of Choices

| Decision | Choice | Requirement it supports |
|---|---|---|
| Detection method | Per-space classification | Status per space |
| Model | Small CNN, baseline classical model | Accuracy under local conditions |
| Processing location | Local device at the site | Limited personal data; works with weak internet |
| Database | PostgreSQL | Audit log and operator corrections |
| Backend language | Go | Live updates and one simple server for the pilot |
| Live updates | WebSocket + REST | Freshness indicator |
| Mobile | Flutter (cross-platform) | Both platforms with a two-person team |
| Operator panel | Web app | Corrections, closures, sessions, reports |
| Entry and exit | Plate recognition, or in-app check-in as fallback | Sessions without depending on gate cameras |
| Payment | Local gateway in test mode, idempotent, webhook-confirmed | Payment without real money and without double charge |
| Map and routing | 2GIS | City map, gas stations, EV chargers, route |
| Driver identity | Anonymous browsing, phone + SMS for sessions | Minimal personal data |

## 15. Open Risks
- Per-space accuracy may drop under snow; fallback is object detection (Option B in Decision 1).
- Camera permissions and fixed position must be agreed with the partner before development.
- Server location must be confirmed against Kazakhstani personal-data rules with the supervisor.
- The baseline and CNN comparison depends on enough labeled local images, which must be collected during the pilot
- Plate recognition accuracy on Kazakhstani plates at night and in snow is unknown; failures go to the operator and are measured.
- The payment provider's test mode and webhook must be checked before development.
- 2GIS API keys and terms must be confirmed for the pilot.
