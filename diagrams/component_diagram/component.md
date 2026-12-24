# Component Diagram

UML component diagram of the pilot: the components inside the edge device and the backend application, the two client apps, the database, external services, and the interfaces between them.

**Source:** `docs/06-architecture/architecture.md`, Section 5 (components) and Section 13 (interfaces). Keep both in sync.

![Component diagram](component.svg)

## Edge device (at the site)

| Component | Responsibility | Requirements |
|---|---|---|
| Frame source | Reads the space camera stream at 1 frame per second; can read a recorded video file for repeatable tests | FR-41 |
| View checker | Detects a dark frame, a covered lens or a moved camera; lost view → affected spaces `unknown` | FR-44 |
| Space classifier | Crops each space by its polygon and classifies it as `occupied` or `free` with a confidence value (small CNN; SVM baseline offline) | FR-41, FR-47 |
| Smoother + confidence filter | Confidence below 0.85 → `unknown`; a new state is reported after 3 equal consecutive frames | FR-42, FR-43 |
| Plate reader (mode A) | Reads entry and exit cameras; sends plate text, confidence and time; images stay in memory | FR-27, FR-28, NFR-05 |
| Outbox | Stores every observation and gate event in a local SQLite queue; deletes it after the server confirms | NFR-03 |
| Uploader | Sends a batch every second and the full state at least every 5 s; downloads the layout | FR-09, FR-41 |

## Backend application (Kazakhstan)

| Component | Responsibility | Owns data | Requirements |
|---|---|---|---|
| Ingest | Checks the device token and time, stores observations and gate events | `observation`, `gate_event` | FR-41, NFR-03 |
| Status engine | Computes displayed state and parking summary; sweeper marks stale spaces `unknown` every second | `space_state`, `state_history` | FR-02, FR-03, FR-08 |
| Realtime hub | Snapshot on connect, then changes: states, summary, sessions, barrier | — | FR-09, FR-15, FR-23, FR-30 |
| Auth and access | Operator login (15-min idle timeout), driver SMS sign-in, roles, parking checks | `user_account`, `user_area`, `driver`, `vehicle` | FR-17, FR-31, NFR-10 |
| Closures | Opens and removes closures; rejects an empty reason | `closure` | FR-10, FR-33, FR-34 |
| Corrections | Creates, removes and expires corrections; keeps the detected value | `correction` | FR-35 |
| Sessions | Session state machine: entry, exit, amount, payment wait, exit allowed, review | `parking_session` | FR-19 – FR-21, FR-27 – FR-29, FR-36, FR-37 |
| Tariffs | Tariff storage and amount calculation | `tariff` | FR-21, FR-40 |
| Payments | Payment with idempotency key, signed webhook, safe retry | `payment` | FR-22 – FR-25, NFR-07 |
| Barrier adapter | Simulated barrier: publishes "open" to the operator screen | `barrier_event` | FR-30 |
| Audit | Writes and reads the append-only log | `audit_log` | FR-38, NFR-04 |
| Reports | Quality report: Unknown share, corrections, failed recognitions | reads history, corrections, gate events | FR-39 |
| Layout and devices | Parkings, areas, spaces, polygons, distances, devices, tokens | `parking`, `area`, `space`, `device` | FR-01, FR-05, FR-13 |

Modules talk to each other only through their public functions, never through each other's tables.

## Clients, storage and external services

| Element | Description |
|---|---|
| Driver mobile app | Flutter (one codebase for Android and iOS); 2GIS map and route; schematic; route target choice; session and payment screens; applies the 30-second freshness rule itself (FR-11) |
| Operator web panel | React + TypeScript (proposed); overview, closures, corrections, problem sessions, barrier screen, log, report; admin screens |
| PostgreSQL | One database for all modules; `audit_log` is append-only |
| 2GIS | Map, routing, gas stations and EV chargers (called from the app) |
| Payment provider | Test mode; payment page and webhook |
| SMS gateway | One-time sign-in codes |

## Interfaces

| ID | Interface | Between | Protocol and access |
|---|---|---|---|
| I1 | Observation and gate event ingest | Uploader → Ingest | HTTPS POST, device token |
| I2 | Device configuration | Uploader → Layout and devices | HTTPS GET, device token |
| I3 | Driver API | Driver app → Backend | HTTPS REST; public for map and states, driver token for sessions |
| I4 | Live updates | Realtime hub → both apps | WSS; public states, private driver session, operator token |
| I5 | Operator and admin API | Operator panel → Backend | HTTPS REST, user token |
| I6 | Payments | Payments ↔ Payment provider | HTTPS; signed webhook |

Endpoints and message formats are described in `docs/06-architecture/architecture.md`, Section 13.
