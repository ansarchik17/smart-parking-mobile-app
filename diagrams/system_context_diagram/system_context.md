# System Context Diagram

C4 level 1 view of the pilot: the Smart Parking system is shown as one box, and everything outside it is a person or an external system.

**Source:** `docs/06-architecture/architecture.md`, Section 3. Keep both in sync.

> **Note:** `system_context.svg` was drawn for the earlier version and does not yet show the gate camera, the payment provider, the SMS provider or the map provider. Redraw it from the Mermaid source in the architecture document.

![System context diagram](system_context.svg)

| Element | Type | How it interacts | Data exchanged |
|---|---|---|---|
| Driver | Person | Mobile app; map and scheme without sign-in, entry and payment with a phone account | Space states, counter, route, entry time, amount, payment status |
| Parking operator | Person | Web panel, logged in | Closures, corrections, audit log, history, quality report |
| Administrator | Person | Web panel, `admin` role | Layout, lane graph, camera assignment, tariff, operator accounts, device tokens |
| Space cameras | External system | Edge device reads their streams (RTSP) | Video frames, processed in memory and never stored |
| Gate camera | External system | Edge device reads its stream (RTSP) | Video frames, processed in memory and never stored |
| Payment provider | External system | Backend creates a payment; the app opens the provider's page; the provider calls the backend back | Amount, session reference, payment ID, status; no card data reaches the system |
| SMS provider | External system | Backend sends a sign-in code | Phone number and code |
| Map provider | External system | The app loads map tiles | Map area only |
| Time server (NTP) | External system | Edge device and server sync their clocks | Time only |

**Outside the system on purpose** (proposal, Section 8): advance bookings, barriers and access control, license plate recognition, push notification services, more than one parking lot.
