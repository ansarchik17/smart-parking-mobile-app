# System Context Diagram

C4 level 1 view of the pilot: the Smart Parking system is shown as one box, and everything outside it is a person or an external system.

**Source:** `docs/06-architecture/architecture.md`, Section 3. Keep both in sync.

![System context diagram](system_context.svg)

| Element | Type | How it interacts | Data exchanged |
|---|---|---|---|
| Driver | Person | Mobile app; map without account, session and payment with a phone account | Summary, space states with source and time, route, guarantee status, timer, amount, payment result |
| Parking operator | Person | Web panel, logged in | Spaces, counter, reconciliation results, closures, corrections, action log, quality report |
| Administrator | Person | Web panel, `admin` role | Layout, cameras, distances, tariff, operator accounts, device tokens |
| Space cameras | External system | Edge device reads each stream | Frames, processed in memory and never stored |
| Gate camera | External system | Edge device reads the stream | Frames, processed in memory; only "crossing in/out + time" leaves the device |
| 2GIS | External system | Map SDK called from the driver app | Map, route to the parking entrance |
| Payment provider | External system | Backend creates a payment; the provider calls a signed webhook | Session id, amount, status, receipt link; no card data in our system |
| SMS gateway | External system | Backend sends a one-time code | Phone number, code |
| Time server (NTP) | External system | Edge device and server sync their clocks | Time only |

**Outside the system on purpose:** booking a specific space; license plate recognition; a barrier; storing names, plates or trip history; push notifications; more than one parking.
