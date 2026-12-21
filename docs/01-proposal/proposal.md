# Project Proposal: Smart Parking for One Pilot Parking of a Business Center in Astana

## 1. Project Information
- **Project title:** Smart Parking Mobile App (working name: Turaq)
- **Team members:** Ansar Keles - backend and architecture, Bigali Nugmash - frontend and machine learning
- **Supervisor:** Askar Khaimuldin
- **Repository:** https://github.com/ansarchik17/smart-parking-mobile-app
- **Task tracker:** https://bigali.youtrack.cloud/projects/SPM

## 2. Problem Statement
Drivers visiting a business center in Astana cannot know, before they arrive, whether there is a free space in its parking. Map apps show where parkings are, not whether a space is free now. Where a number of free spaces is shown, it is not clear how old the number is or what happens when the data source fails. Snow, snow removal and short daylight change the number of usable spaces within hours.

The result is the **useless trip**: the driver comes to a parking that is full, searches inside it, or leaves. Even after entering, the driver is not sure a space will be left for them. Leaving has its own friction: the driver has to find out how long they stayed and how much to pay.

The parking operator closes spaces for snow or repairs and fixes camera errors, but cannot see how reliable the data shown to drivers is.

## 3. Target Users
- **Drivers:** visitors and employees who need a space at the business center now.
- **Parking operator (buyer):** the property manager or operator of the partner business center, responsible for the parking and its data.
- **Pilot users:** tenants, employees and visitors of one partner business center.

## 4. Aim
To develop a system for one pilot parking that shows which spaces are free together with the source and time of the information, routes the driver to the nearest free space, guarantees a space to a driver who entered while free spaces were available, and takes a real payment on exit, so that drivers make fewer useless trips.

**Thesis question:** do drivers make fewer useless trips when they see honest per-space information (including "unknown") and a free-space count backed by a guarantee?

## 5. Objectives
1. Measure how often useless trips happen at the pilot parking today (baseline).
2. Compare existing solutions (2GIS, Yandex Maps, UIMS Parking, Parqour, Car ID, Parquery, Parkopedia) against fixed criteria.
3. Define requirements: four space states, freshness, the free-space counter, the count guarantee, reconciliation, sessions and payment, with acceptance criteria.
4. Design the architecture and select key technologies with justified alternatives.
5. Train a small CNN that classifies the image from the camera above a space as occupied or free by day, at night and in snow, and compare it with an SVM baseline.
6. Build a gate counter that counts cars crossing the entry/exit line with direction, and the reconciliation of the counter with the space cameras.
7. Implement the driver app, the operator panel, the backend and the edge device for one parking of 15–30 spaces.
8. Evaluate detection, counting, latency, guarantee violations and the effect on useless trips against the baseline.

## 6. Proposed Solution

### 6.1 App screens
1. **Map with one point:** the pilot parking, with "free 12, occupied 8, updated 3 s ago".
2. **Parking schematic** of 15–30 spaces. Each space is colored by state: free, occupied, temporarily unavailable, unknown. The source and time of the last update are shown.
3. **Route** to the nearest free space on the schematic.
4. **Entry and exit:** the driver marks entry in the app; on exit sees the amount and pays.
5. **Account** with a phone number and an SMS code. Name, license plate and trip history are not stored.

### 6.2 What the system does
- **Space cameras.** A camera above each space detects whether it is occupied about once per second. If the camera is not sure or cannot see the space, the state is "unknown".
- **Counter of free and occupied spaces.** A camera above the gate counts a car only when it crosses the entry or exit line, taking the direction into account.
- **Count guarantee.** A driver who entered while the counter was above zero is guaranteed a free space. The guarantee is about the number of spaces, not a specific space.
- **Reconciliation every 10 seconds.** If the counter differs from the space cameras by more than 2 spaces, the counter is set to the camera value and the discrepancy is written to the log.
- **Payment.** Parking time is counted from the entry mark to the exit mark, by the parking's tariff. Payment is made by an external provider; the system stores no cards or card data.
- **Operator panel.** Closing spaces with a reason, corrections with a reason, action log, data quality report.

### 6.3 Driver flow
1. Open the app → map with the pilot parking and its summary.
2. Select the parking → schematic with colored spaces; tap a space to see the source and time.
3. "Route to the nearest free space" → the nearest Free space is highlighted with the path from the entrance; no Free space → "no free spaces".
4. Enter and tap "I have entered" → "Space guaranteed" if the counter was above zero.
5. Park; if the target was taken on the way, the app suggests the next free space.
6. The app shows the time and the current amount.
7. Tap "I am leaving" → "2 h 10 min, 1 000 ₸" → pay on the provider's page → "Paid" and a receipt.
8. Payment failed → "payment failed, amount due"; try again; never charged twice.
9. A guaranteed driver who found no space taps "I could not find a free space"; the operator sees it at once.

### 6.4 Operator flow
1. See all spaces with state, source and time; the counter; the camera count; the last reconciliation.
2. Close a space with a reason (snow, repair); reopen it.
3. Correct a wrong space state or the counter, with a reason.
4. Read the action log and the quality report: share of "unknown", corrections, reconciliation discrepancies, guarantee violations, failed payments.

**There is no booking.** No specific space is reserved. The only promise is the count guarantee.

## 7. Expected Outcomes
- A working pilot with measured classification quality (CNN vs. SVM) across daylight, night and snow.
- Measured gate counting accuracy and counter error, with and without reconciliation.
- Measured guarantee violations.
- A working entry–exit–payment flow with real payments and no double charge.
- A measured change in useless trips and search time compared with a baseline period.

## 8. Project Scope

### In scope
- Mobile app for drivers (Android and iOS, cross-platform): map with one point, schematic with four states and source/time, route to the nearest free space, entry and exit marks, payment, phone account.
- One camera above each space (15–30 spaces) and one camera above the gate, connected to an edge device at the site.
- Small CNN for space occupancy (day, night, snow) and an SVM baseline; gate counter with direction.
- Free-space counter, count guarantee, reconciliation every 10 seconds.
- Real payment through an external provider; the partner business center is the merchant.
- Operator web panel: closures, corrections, action log, quality report.
- Backend in Kazakhstan; baseline measurement and a 2-week usage pilot.

### Out of scope
- Booking or reserving a specific space.
- License plate recognition; storing names, plates or trip history.
- A barrier or any physical access control.
- Availability forecasting and dynamic pricing.
- More than one parking, city or commercial deployment.

### Assumptions
- The partner allows a camera above each space and one above the gate, with power and network.
- The partner signs a merchant agreement with the payment provider.
- The partner names a responsible person who confirms reference states during evaluation.
- Drivers who use sessions give consent to processing of their phone number.

### Constraints
- Time until the pre-defense dates set by the department.
- Team of two with limited hours per week.
- Site access, camera mounting and the merchant agreement depend on the partner.
- Personal data (phone numbers) must be stored in Kazakhstan.

## 9. Competitive Positioning
Camera-based occupancy detection, counting at the gate and in-app payment all exist in the market (for example Parquery for detection, Parqour and Car ID for access and payment). The project does not claim a first-of-kind feature.

Its difference is the combination for one parking: **per-space data with its source and time** (including "unknown"), **a free-space count backed by a guarantee**, a route to the nearest free space, and a simple entry–exit–payment flow, **without collecting the driver's name, plate or trip history**.

## 10. Engineering Complexity
- Classifying each space from its own camera under night, snow, glare and a dirty lens; comparing a CNN with an SVM baseline; turning low confidence into "unknown".
- Counting cars at the gate with direction, so that a car that stops or reverses before the line is not counted.
- Keeping the counter correct: cars in transit, missed crossings, closures, and reconciliation with the cameras without hiding real errors.
- Choosing and updating the route target while states change, never choosing an unknown space.
- A session and payment flow that never charges twice and keeps no trip history.
- Keeping the displayed state consistent with closures and corrections, with every change logged.
