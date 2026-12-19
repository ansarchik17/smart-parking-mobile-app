# Component Diagram

UML component diagram of the pilot: the components inside the edge device and the backend application, the two client apps, the database, the external providers, and the interfaces between them.

**Source:** `docs/06-architecture/architecture.md`, Section 5 (components) and Section 14 (interfaces). Keep both in sync.

> **Note:** `component.svg` was drawn for the earlier version and does not yet show the gate pipeline, the counter, sessions, payments or the external providers. Redraw it from the Mermaid source in the architecture document.

![Component diagram](component.svg)

## Edge device (at the site)

| Component | Responsibility | Requirements |
|---|---|---|
| Space frame source | Reads each space camera stream at 1 frame per second; can read recorded video for repeatable tests | FR-26 |
| View checker | Detects a dark frame, a covered lens or a moved camera; lost view → affected spaces `unknown` | FR-29 |
| Space classifier | Crops each space by its polygon and classifies it as `occupied` or `free` with a confidence value | FR-26 |
| Smoother + confidence filter | Confidence below 0.85 → `unknown`; a new state is reported after 3 equal consecutive frames | FR-27, FR-28 |
| Gate frame source | Reads the gate camera stream at the rate the tracker needs | FR-30 |
| Vehicle detector and tracker | Finds vehicles in the gate frame and follows each one | FR-30 |
| Line-crossing counter | Emits an `in` or `out` event only when a vehicle fully crosses the line; turn-backs emit nothing | FR-30 |
| Outbox | Stores every observation and gate event in a local SQLite queue; deletes it after the server confirms | NFR-04 |
| Uploader | Sends a batch every second and the full state with camera health at least every 5 s; downloads the layout | FR-11, FR-26, FR-31 |

## Backend application (Kazakhstan)

| Component | Responsibility | Owns data | Requirements |
|---|---|---|---|
| Ingest | Checks the device token and time, stores observations and gate events, passes them on | `observation`, `gate_event` | FR-26, FR-30, FR-35, NFR-04 |
| Status engine | Computes the displayed state; sweeper marks stale spaces `unknown` every second | `space_state`, `state_history` | FR-09, FR-10, FR-35 |
| Counter and reconciliation | Applies gate events and closures; reconciles with the cameras every 10 s | `counter`, `reconciliation` | FR-31, FR-33, FR-34, FR-41 |
| Sessions and guarantees | Entry mark, guarantee decision, amount on exit, unlinking after payment | `parking_session`, `guarantee_hold` | FR-17 – FR-20, FR-24, FR-25, FR-32 |
| Payments | Creates payments at the provider; checks callbacks; closes sessions | `payment` | FR-21 – FR-23, NFR-08 |
| Realtime hub | Sends a snapshot on connect, then changes of states and the counter | — | FR-10, FR-11 |
| Auth and access | Driver sign-in by SMS code; operator login, sessions with 15-min idle timeout, roles | `driver_account`, `sms_code`, `user_account` | FR-01, FR-02, FR-04, FR-37, NFR-09, NFR-12 |
| Closures | Opens and removes closures; rejects an empty reason | `closure` | FR-12, FR-38, FR-39 |
| Corrections | Space corrections (created, removed, expired; detected value kept) and counter corrections | `correction` | FR-40, FR-41 |
| Audit | Writes and reads the append-only log | `audit_log` | FR-42, NFR-05 |
| Reports | Data quality report for a period | reads `state_history`, `observation`, `correction`, `reconciliation`, `parking_session`, `audit_log` | FR-44 |
| Layout, devices and tariff | Parking, spaces, polygons, lane graph, cameras, devices, tokens, tariff | `parking`, `space`, `lane_node`, `lane_edge`, `camera`, `device`, `tariff` | FR-05, FR-06, FR-14, FR-20 |

Modules talk to each other only through their public functions, never through each other's tables.

## Clients, storage and external systems

| Element | Description |
|---|---|
| Driver mobile app | React Native or Flutter; map, scheme and route without sign-in; entry, exit and payment with a phone account; computes the route on the lane graph; applies the 10-second freshness rule itself (FR-13) |
| Operator web panel | React + TypeScript (proposed); operator screens and admin screens (role `admin`) over I5 and I4 |
| PostgreSQL | One database for all modules; `audit_log` is append-only (no UPDATE or DELETE rights for the application user) |
| Payment provider | Hosted payment page and signed callbacks (I7) |
| SMS provider | Delivers sign-in codes (I6) |
| Map provider | Map tiles for the app (I8) |

## Interfaces

| ID | Interface | Between | Protocol and access |
|---|---|---|---|
| I1 | Observation and gate event ingest | Uploader → Ingest | HTTPS POST, device token |
| I2 | Device configuration | Uploader → Layout and devices | HTTPS GET, device token |
| I3 | Driver API | Driver mobile app → Backend | HTTPS REST; public read endpoints, driver token for sessions and payments |
| I4 | Live updates | Realtime hub → both apps | WSS; public for drivers, token for operators |
| I5 | Operator and admin API | Operator web panel → Auth and access → modules | HTTPS REST, user token |
| I6 | SMS sending | Auth and access → SMS provider | HTTPS, provider API key |
| I7 | Payments | Payments ↔ payment provider; app → provider's page | HTTPS, provider API key, signed callback |
| I8 | Map tiles | Driver mobile app → Map provider | HTTPS, provider key |

Endpoints and message formats are described in `docs/06-architecture/architecture.md`, Section 14.
