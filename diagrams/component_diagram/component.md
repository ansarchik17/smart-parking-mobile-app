# Component Diagram

UML component diagram of the pilot: the components inside the edge device and the backend application, the two client apps, the database, external services, and the interfaces between them.

**Source:** `docs/06-architecture/architecture.md`, Section 5 (components) and Section 14 (interfaces). Keep both in sync.

![Component diagram](component.svg)

## Edge device (at the parking)

| Component | Responsibility | Requirements |
|---|---|---|
| Frame source | Reads each space camera at about 1 frame per second and the gate camera at 10–15 fps; can play recorded video for repeatable tests | FR-34 |
| View checker | Detects a dark, covered, frozen or moved camera, or a missing stream; that space → `unknown` with reason `view_lost` | FR-37 |
| Space classifier | Classifies the image of one space (top-down view, fixed crop) as `occupied` or `free` with a confidence (small CNN; the SVM baseline runs offline for comparison) | FR-34, FR-39 |
| Confidence filter + smoother | Confidence below the threshold (starts at 0.85) → `unknown` (`low_confidence`). A new state is accepted after 3 equal readings | FR-35, FR-36 |
| Gate counter | Detects vehicles, tracks them across frames, and emits an event only when a track crosses the virtual line; direction from the crossing side. No plate reading; frames stay in memory | FR-29, NFR-03, NFR-06 |
| Outbox | Writes every reading and gate event to a local SQLite queue before sending; deletes it after the server confirms | NFR-04 |
| Uploader | Sends a batch every second and a heartbeat with all space states at least every 5 s; downloads the layout and camera mapping | FR-08, FR-34 |

## Backend application (Kazakhstan)

| Component | Responsibility | Owns data | Requirements |
|---|---|---|---|
| Ingest | Checks the device token and time; stores readings and gate events; passes them on | `observation`, `gate_event` | FR-34, FR-40, NFR-04 |
| Status engine | Computes the displayed state of each space (Section 6); sweeper every second | `space_state`, `state_history` | FR-04 – FR-07 |
| Counter + reconciler | Applies gate events to the counter; marks entries guaranteed; reconciles every 10 s; applies operator counter corrections | `counter`, `reconciliation` | FR-02, FR-21, FR-29 – FR-33, FR-46 |
| Realtime hub | Snapshot on connect, then changes: space states, summary, session updates | — | FR-08, FR-14, FR-25 |
| Auth and access | Operator login (15-min idle timeout), driver SMS sign-in, roles, parking checks, account deletion | `user_account`, `user_parking`, `driver_account` | FR-16, FR-19, FR-41, NFR-12 |
| Closures | Opens and removes closures; rejects an empty reason; tells the counter | `closure` | FR-09, FR-43, FR-44 |
| Corrections | Space-state corrections (with expiry) and counter corrections; keeps the detected value | `correction` | FR-45, FR-46 |
| Sessions | Session state machine (Section 8); links an entry mark to a gate event; guarantee status; violation reports; unlinks paid sessions | `parking_session`, `guarantee_report` | FR-20 – FR-23, FR-28 |
| Tariffs | Tariff storage and amount calculation | `tariff` | FR-23, FR-49 |
| Payments | Creates a payment with an idempotency key, handles the signed webhook, retries safely | `payment` | FR-24 – FR-27, NFR-08, NFR-09 |
| Action log | Writes and reads the append-only log | `action_log` | FR-47, NFR-05 |
| Reports | Data quality report for a period | reads history, corrections, reconciliation, reports, payments | FR-48 |
| Layout and devices | Parking, spaces, distances, camera-to-space mapping, gate line, devices, tokens | `parking`, `space`, `camera`, `device` | FR-01, FR-04, FR-12 |

Modules talk to each other only through their public functions, never through each other's tables.

## Clients, storage and external services

| Element | Description |
|---|---|
| Driver mobile app | React Native or Flutter; 2GIS map with one point; schematic with source and time; route target choice; entry/exit marks, guarantee status, payment; applies the 10-second freshness rule itself (FR-10) |
| Operator web panel | React + TypeScript (proposed); overview with counter and reconciliation, closures, corrections, action log, quality report; admin screens |
| PostgreSQL | One database for all modules; `action_log` is append-only |
| 2GIS | Map and route to the parking entrance (called from the app) |
| Payment provider | Real payments; hosted payment page and signed webhook; sandbox for tests |
| SMS gateway | One-time sign-in codes |

## Interfaces

| ID | Interface | Between | Protocol and access |
|---|---|---|---|
| I1 | Readings and gate events | Edge → Ingest | HTTPS POST, device token |
| I2 | Device configuration | Edge → Layout and devices | HTTPS GET, device token |
| I3 | Driver API | Mobile app → Backend | HTTPS REST; public for map and states, driver token for sessions and payment |
| I4 | Live updates | Realtime hub → apps | WSS; public channel for states and summary, private channel for the driver's session, token for operators |
| I5 | Operator and admin API | Operator panel → Backend | HTTPS REST, user token |
| I6 | Payments | Backend ↔ Payment provider | HTTPS; webhook with signature |

Endpoints and message formats are described in `docs/06-architecture/architecture.md`, Section 14.
