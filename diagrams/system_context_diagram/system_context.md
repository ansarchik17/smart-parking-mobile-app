# System Context Diagram

C4 level 1 view of the pilot: the Smart Parking system is shown as one box, and everything outside it is a person or an external system.

**Source:** `docs/06-architecture/architecture.md`, Section 3. Keep both in sync.

![System context diagram](system_context.svg)

| Element | Type | How it interacts | Data exchanged |
|---|---|---|---|
| Driver | Person | Mobile app; map without account, sessions and payment with account | Summary, space states, route, session time, amount, payment result |
| Parking operator | Person | Web panel, logged in | Spaces, closures, corrections, sessions, barrier state, audit log, quality report |
| Administrator | Person | Web panel, `admin` role | Layout, space distances, tariff, operator accounts, device tokens |
| Space camera | External system | Edge device reads its stream (RTSP) | Video frames, processed in memory and never stored |
| Entry and exit cameras | External system | Edge device reads their streams (mode A only) | Video frames; only plate text and time leave the device |
| 2GIS | External system | Map SDK and APIs called from the driver app | Map, route to the parking entrance, gas stations, EV chargers |
| Payment provider | External system | Backend creates a payment; provider calls a webhook with the result | Session id, amount, payment status; no card data in our system |
| SMS gateway | External system | Backend sends a one-time sign-in code | Phone number, code |
| Time server (NTP) | External system | Edge device and server sync their clocks | Time only |

**Outside the system on purpose:** booking or reserving spaces, a physical barrier controller (simulated on the operator screen), real money (test mode only), push notifications.
