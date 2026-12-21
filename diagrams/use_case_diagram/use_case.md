# Use Case Diagram

UML use case diagram of the pilot: who uses the Smart Parking system and for what. Primary actors start a use case; secondary actors (2GIS, payment provider, cameras) support it.

**Source:** `docs/06-architecture/architecture.md`, Section 4. Keep both in sync.

![Use case diagram](use_case.svg)

## Actors

| Actor | Type | Description |
|---|---|---|
| Driver | Primary | Visitor or employee of the business center; browses without an account, signs in for sessions and payment |
| Parking operator | Primary | Representative of the partner business center; uses the web panel |
| Administrator | Primary | Project team member who sets up layout, tariff, operators and devices |
| Timer | Primary | Starts scheduled processing (detection and staleness check) |
| Space camera | Secondary | Supplies images for occupancy detection; frames are never stored |
| Entry/exit camera | Secondary | Supplies images for plate reading (mode A only) |
| 2GIS | Secondary | Map, route, gas stations and EV chargers |
| Payment provider | Secondary | Takes payment in test mode and reports the result |

## Use cases

| ID | Use case | Actor | Requirements |
|---|---|---|---|
| UC-01 | View city map with parking summary | Driver | FR-01 – FR-04 |
| UC-02 | View parking schematic with space states | Driver | FR-05 – FR-07, FR-09, FR-10 |
| UC-03 | See Unknown instead of stale data | Driver | FR-03, FR-08, FR-11 |
| UC-04 | Get route to the nearest free space | Driver | FR-12 – FR-14, FR-16 |
| UC-05 | Re-route when the target space is taken | Driver | FR-15 |
| UC-06 | Sign in and add vehicle | Driver | FR-17, NFR-05 |
| UC-07 | Check in (mode B) | Driver | FR-19 |
| UC-08 | See parking time | Driver | FR-20 |
| UC-09 | See amount and pay on exit | Driver, Payment provider | FR-21 – FR-23, FR-25 |
| UC-10 | See payment failed and amount due | Driver | FR-24, FR-25 |
| UC-11 | Log in / log out | Operator, Administrator | FR-31, NFR-10 |
| UC-12 | Monitor spaces, counter and open sessions | Operator | FR-32 |
| UC-13 | Close space with reason | Operator | FR-33 |
| UC-14 | Remove closure | Operator | FR-34 |
| UC-15 | Correct camera state | Operator | FR-35 |
| UC-16 | Resolve problem session | Operator | FR-36, FR-37 |
| UC-17 | See barrier state | Operator | FR-30 |
| UC-18 | View audit log | Operator | FR-38, NFR-04 |
| UC-19 | View data quality report | Operator | FR-39 |
| UC-20 | Record audit entry | System (included) | FR-38 |
| UC-21 | Manage operators, layout, tariff, devices | Administrator | FR-31, FR-40 |
| UC-22 | Detect space states | Timer, Space camera | FR-41 – FR-44, FR-46 |
| UC-23 | Mark stale data as Unknown | Timer | FR-03, FR-08 |
| UC-24 | Record entry and exit by plate | Entry/exit camera | FR-27 – FR-29 |

## Relationships

- **«include»:** UC-13, UC-14, UC-15, UC-16 and UC-21 include UC-20, so every operator change writes an audit entry automatically.
- **«extend»:** UC-03 extends UC-01 and UC-02 when data is older than 30 s; UC-05 extends UC-04 when the target space is no longer free; UC-10 extends UC-09 when payment is declined.
- **Login** (UC-11) is a precondition for every operator and administrator use case. Driver sign-in (UC-06) is a precondition for UC-07 – UC-10 only; the map, schematic and route work without it.

Main and alternative flows for each use case are described in `docs/06-architecture/architecture.md`, Section 4.3.
