# Use Case Diagram

UML use case diagram of the pilot: who uses the Smart Parking system and for what. Primary actors are on the left; secondary actors (SMS provider, map provider, payment provider, space cameras, gate camera) are on the right.

**Source:** `docs/06-architecture/architecture.md`, Section 4. Keep both in sync.

> **Note:** `use_case.svg` was drawn for the earlier version (driver without an account, no route, no payment, no counter). Redraw it from the Mermaid source in the architecture document.

![Use case diagram](use_case.svg)

## Actors

| Actor | Type | Description |
|---|---|---|
| Driver | Primary | Visitor or employee of the business center; uses the mobile app; signs in with a phone number for entry and payment |
| Parking operator | Primary | Representative of the partner business center; uses the web panel |
| Administrator | Primary | Project team member who sets up layout, lanes, cameras, tariff, operators and devices |
| Timer | Primary | Starts continuous and scheduled processing: detection, gate counting, staleness check, reconciliation |
| SMS provider | Secondary | Delivers sign-in codes |
| Map provider | Secondary | Supplies map tiles |
| Payment provider | Secondary | Takes the payment on its own page and confirms it |
| Space cameras | Secondary | Supply images for per-space detection; frames are never stored |
| Gate camera | Secondary | Supplies images for counting entries and exits; frames are never stored |

## Use cases

| ID | Use case | Actor | Requirements |
|---|---|---|---|
| UC-01 | Sign in with phone and SMS code | Driver, SMS provider | FR-01, FR-02, NFR-09 |
| UC-02 | View map with the pilot parking | Driver, Map provider | FR-05 |
| UC-03 | View parking scheme with space states | Driver | FR-06 – FR-13 |
| UC-04 | Follow route to nearest free space | Driver | FR-14 – FR-16 |
| UC-05 | Mark entry | Driver | FR-17 – FR-19, FR-32 |
| UC-06 | Exit and pay | Driver, Payment provider | FR-20 – FR-24 |
| UC-07 | Report no free space | Driver | FR-25 |
| UC-08 | Delete account | Driver | FR-04 |
| UC-09 | Log in / log out | Operator, Administrator | FR-37, NFR-12 |
| UC-10 | Monitor states, counter and freshness | Operator | FR-43 |
| UC-11 | Close space or parking | Operator | FR-38 |
| UC-12 | Remove closure | Operator | FR-39 |
| UC-13 | Correct space state | Operator | FR-40 |
| UC-14 | Correct counter | Operator | FR-41 |
| UC-15 | View action log | Operator | FR-42, NFR-05 |
| UC-16 | View data quality report | Operator | FR-44 |
| UC-17 | Manage operator accounts | Administrator | Supports FR-37 |
| UC-18 | Configure layout, lanes, cameras and tariff | Administrator | Supports FR-06, FR-14, FR-20, FR-26 |
| UC-19 | Register edge device | Administrator | Supports FR-26, FR-30 |
| UC-20 | Detect space states | Timer, Space cameras | FR-26 – FR-29, FR-36 |
| UC-21 | Count gate crossings | Timer, Gate camera | FR-30, FR-31, FR-36 |
| UC-22 | Mark stale data as Unknown | Timer | FR-09, FR-10 |
| UC-23 | Reconcile counter with cameras | Timer | FR-33, FR-34 |
| UC-24 | Record audit entry | System (included) | FR-42 |

## Relationships

- **«include»:** UC-11, UC-12, UC-13, UC-14, UC-17, UC-18, UC-19 and UC-23 include UC-24, so every change of data, including an automatic counter adjustment, writes an audit entry.
- **«extend»:** UC-07 extends UC-04 when a driver with a guaranteed session finds no free space.
- **Driver sign-in** (UC-01) is a precondition of UC-05 to UC-08; UC-02 to UC-04 work without it.
- **Operator login** (UC-09) is a precondition for every other operator and administrator use case, not an included use case.

Main and alternative flows for each use case are described in `docs/06-architecture/architecture.md`, Section 4.3.
