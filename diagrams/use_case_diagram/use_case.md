# Use Case Diagram

UML use case diagram of the pilot: who uses the Smart Parking system and for what. Primary actors start a use case; secondary actors (2GIS, payment provider, cameras) support it.

**Source:** `docs/06-architecture/architecture.md`, Section 4. Keep both in sync.

![Use case diagram](use_case.svg)

## Actors

| Actor | Type | Description |
|---|---|---|
| Driver | Primary | Visitor or employee of the business center; browses without an account, signs in by phone and SMS code for a session and payment |
| Parking operator | Primary | Representative of the partner business center; uses the web panel |
| Administrator | Primary | Project team member who sets up layout, cameras, tariff and operators |
| Timer | Primary | Starts scheduled processing: detection, staleness check, reconciliation every 10 s |
| Space camera | Secondary | Camera above each space; supplies images for occupancy detection; frames are never stored |
| Gate camera | Secondary | Camera above the gate; supplies images for counting crossings with direction; no plates are read |
| 2GIS | Secondary | Map and route to the parking entrance |
| Payment provider | Secondary | Takes the real payment and reports the result by a signed webhook |

## Use cases

| ID | Use case | Actor | Requirements |
|---|---|---|---|
| UC-01 | View map with parking summary | Driver | FR-01 – FR-03 |
| UC-02 | View schematic | Driver | FR-04 – FR-06, FR-08, FR-09 |
| UC-03 | See Unknown instead of stale data | Driver | FR-03, FR-07, FR-10 |
| UC-04 | Get route to the nearest free space | Driver | FR-11 – FR-13, FR-15 |
| UC-05 | Re-route when the target is taken | Driver | FR-14 |
| UC-06 | Sign in | Driver | FR-16, NFR-06 |
| UC-07 | Mark entry and see guarantee status | Driver | FR-20, FR-21 |
| UC-08 | See parking time and amount | Driver | FR-22 |
| UC-09 | Mark exit and pay | Driver, Payment provider | FR-23 – FR-25, FR-27 |
| UC-10 | See payment failed | Driver | FR-26, FR-27 |
| UC-11 | Report: no free space found | Driver | FR-28 |
| UC-12 | Log in / log out | Operator, Administrator | FR-41, NFR-12 |
| UC-13 | Monitor spaces, counter, reconciliation | Operator | FR-42 |
| UC-14 | Close space with reason | Operator | FR-43 |
| UC-15 | Reopen space | Operator | FR-44 |
| UC-16 | Correct space state | Operator | FR-45 |
| UC-17 | Correct counter | Operator | FR-46 |
| UC-18 | View action log | Operator | FR-47, NFR-05 |
| UC-19 | View data quality report | Operator | FR-48 |
| UC-20 | Record log entry | System (included) | FR-47 |
| UC-21 | Manage operators, layout, cameras, tariff | Administrator | FR-41, FR-49 |
| UC-22 | Detect space states | Timer, Space camera | FR-34 – FR-38 |
| UC-23 | Mark stale data Unknown | Timer | FR-07, FR-03 |
| UC-24 | Count gate crossing | Gate camera | FR-29 – FR-31 |
| UC-25 | Reconcile counter with cameras | Timer | FR-32, FR-33 |

## Relationships

- **«include»:** UC-14, UC-15, UC-16, UC-17, UC-21 and UC-25 include UC-20, so every operator change and every automatic counter adjustment writes a log entry.
- **«extend»:** UC-03 extends UC-01 and UC-02 when there has been no update for 10 s; UC-05 extends UC-04 when the target space is no longer free; UC-10 extends UC-09 when payment is declined.
- **Login** (UC-12) is a precondition for every operator and administrator use case. Driver sign-in (UC-06) is a precondition for UC-07 – UC-11 only; the map, schematic and route work without it.

Main and alternative flows for each use case are described in `docs/06-architecture/architecture.md`, Section 4.3.
