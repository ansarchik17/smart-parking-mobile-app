# Project Proposal: Honest Parking Availability, Routing and Payment for a Business Center in Astana

## 1. Project Information
- **Project title:** Smart Parking Mobile App (product name: Parkit)
- **Team members:** Ansar Keles - backend and architecture, Bigali Nugmash - frontend and machine learning
- **Supervisor:** Askar Khaimuldin
- **Repository:** https://github.com/ansarchik17/smart-parking-mobile-app
- **Task tracker:** https://bigali.youtrack.cloud/projects/SPM

## 2. Problem Statement
Drivers visiting business centers in Astana often cannot know whether a parking space is actually usable when they arrive. Existing map services show availability that may be outdated, and the physical situation changes quickly with snow, snow removal, short daylight, and temporary closures. "Free" can mean four different things: physically empty, usable, permitted for this driver, or confirmed by current data. Current solutions rarely show which of these they actually know. The result is **useless trips**: the driver comes to a parking that is full or closed and has to search again.

Leaving the parking has its own friction: the driver has to find out how long they stayed, how much it costs, pay, and get through the barrier. Existing local apps solve payment and the barrier, but not the search for a free space.

Parking operators have a related problem: they cannot easily see whether the occupancy data they publish is reliable, how many entries fail to be recognized, or how much manual work is needed to keep the data correct.

## 3. Target Users
- **Drivers:** visitors and employees who need a space near a specific building now.
- **Parking operator (buyer):** the property manager or operator of one partner business center who is responsible for the parking, data quality, and guest experience.
- **Pilot users:** tenants, employees, and visitors of one partner business center.

## 4. Aim
To develop a mobile system that shows parking availability together with how fresh the data is, routes the driver to the nearest free space, and handles entry, parking time, payment, and exit, so that drivers make fewer useless trips and operators can verify and correct the data.

**Thesis question:** do drivers make fewer useless trips when they see honest information about parking spaces, including "unknown" when the data is stale?

## 5. Objectives
1. Identify the availability problem and its frequency in one pilot business center through observation and interviews.
2. Compare existing solutions (2GIS, Yandex Maps, city parking services in Astana, Parqour, Car ID, ParkWS, and international providers such as Parquery) against consistent criteria, focusing on free-space search, data freshness, and status transparency.
3. Define requirements, including the four space states, the freshness rule, the parking session, and payment, with acceptance criteria.
4. Design the architecture and select key technologies with justified alternatives.
5. Train a small CNN that classifies space occupancy by day, at night, and in snow, and compare it with a classical SVM baseline.
6. Implement a prototype for one parking area of 15–30 visible spaces: driver app, operator panel, backend, edge device.
7. Evaluate classification accuracy, latency, and the effect on useless trips against a baseline.

## 6. Proposed Solution

### 6.1 Driver flow
1. **Open the app.** A 2GIS city map with parking points (one in the pilot). Under the point: "free 12, occupied 8, updated 15 s ago". If the data is older than 30 seconds, "unknown" instead of the numbers. The map also shows gas stations and EV chargers, each with its own icon.
2. **Select the parking.** A schematic of 15–30 spaces, each colored by state: free, occupied, temporarily unavailable, unknown. At the bottom: "Route to the nearest free space".
3. **Check for a space.** If there are free spaces, the app shows a route to the nearest one. If not, it says "no free spaces" and does not offer a route.
4. **Drive and park.** The camera over the space detects that it is occupied and the schematic updates. If the target space was taken while the driver was on the way, the route switches to the next free space.
5. **Entry.** The entry camera reads the plate and records the entry time (if the plate recognition option is chosen). Otherwise the driver marks entry in the app.
6. **Parking.** The app shows how long the car has been parked.
7. **Exit.** The exit camera reads the plate and records the time; the system calculates the duration and the amount by the tariff; the app shows "2 h 10 min, 1 000 ₸".
8. **Payment.** The driver pays through a payment provider. In the pilot the provider runs in test mode with no real money.
9. **Barrier.** After a successful payment, the system allows exit. The barrier is simulated: the operator screen shows "open".
10. **Payment failed.** Exit is not allowed; the operator sees the session in the panel and decides what to do; the driver sees "payment failed, amount due". There is no second charge.

### 6.2 Operator flow
1. See the parking state: spaces, the free and occupied counter, open sessions.
2. Close a space with a reason (snow, repair) and correct camera errors.
3. Resolve sessions without a recognized plate or without payment.
4. Review the audit log and the data quality report: share of "unknown", number of corrections, number of failed recognitions.

### 6.3 Components
- A small CNN that classifies each space as occupied or free by day, at night, and in snow, compared with an SVM baseline.
- Driver mobile app: summary, space schematic, 2GIS map with gas stations and EV chargers, route, session and payment.
- Operator web panel: closures, corrections, problem sessions, barrier screen, audit log, quality report.
- Backend: status and freshness logic, sessions, tariffs, payments, audit.
- Edge device at the site: image processing; images never leave the site.

**There is no booking.** The app does not reserve a space; it shows the current state honestly and routes to the nearest free space.

## 7. Expected Outcomes
- A working prototype with measured classification quality (CNN vs. SVM) across daylight, night, and snow.
- A measured change in useless trips and search time compared with a baseline period without the app.
- A working entry–payment–exit flow in test mode, with measured plate recognition and payment failure rates.
- A documented data-trust model, which can be reused for more parkings.

## 8. Project Scope

### In scope
- Mobile application for drivers, built with Flutter: one codebase for Android and iOS.
- City map (2GIS) with the parking point, gas stations and EV chargers, and routing.
- Space schematic with four states and the 30-second freshness rule; route to the nearest free space with re-routing.
- Entry and exit by license plate recognition **or** by in-app check-in, depending on what the partner allows.
- Parking timer, tariff calculation, payment through a provider in **test mode**.
- Simulated barrier on the operator screen.
- Operator web interface: closures, corrections, problem sessions, audit log, quality report.
- Backend for status processing, freshness checks, sessions, payments, and logging.
- Occupancy detection from one existing camera, with documented permission.
- Pilot with one partner business center and one responsible representative.
- Evaluation against the verification plan.

### Out of scope
- Booking or reserving spaces, and quota management.
- Real money and a physical barrier controller.
- Full coverage of all spaces in a large parking facility.
- Forecasting of arrival-time availability.
- Multiple cities, vendors, or commercial deployment (the map supports several parkings, the pilot has one).

### Assumptions
- The partner allows image access from an existing camera with a suitable view of the spaces.
- The partner either allows entry and exit cameras for plate reading, or accepts in-app check-in.
- The partner has a responsible person who confirms the reference state during evaluation.
- Drivers who use sessions and payment give consent to processing of their phone number and plate.

### Constraints
- Time until the pre-defense dates set by the department.
- Team of two people with limited hours per week.
- Site access and camera permissions depend on the partner.
- Personal data (phones, plates) must be stored in Kazakhstan.

## 9. Competitive Positioning
The market already includes mature features: city apps with free-space information, payment and barrier systems with plate recognition (for example Parqour), camera-based occupancy detection (for example Parquery), and access systems with local controllers. The project does not claim to be first in any of these categories.

Its intended difference is the combination for one site: **finding a free space with honest freshness** (including "unknown"), a route to the nearest free space, and a simple entry–payment–exit flow. Parqour offers payment and barrier control but not a search for a free space, and its app ratings are low (2.2 in Google Play and 3.7 in the App Store at the time of review; to be re-checked with the date in the systems comparison).

This positioning must be validated, not assumed. The comparison in `docs/03-systems_comparison` tests whether existing apps show freshness and unknown states.

## 10. Engineering Complexity
- Classification of individual spaces from images under varying lighting, snow cover, and partial occlusion; comparison of a CNN with an SVM baseline.
- Handling of time-based staleness, loss of camera view, and late data after a connection loss.
- Choosing and updating the route target while states change, without ever choosing an unknown space.
- Plate recognition at entry and exit at night and with dirty plates.
- A session and payment state machine that never lets a car out unpaid without an operator decision and never charges twice.
- Keeping the displayed status consistent with the operator's closures and corrections.
