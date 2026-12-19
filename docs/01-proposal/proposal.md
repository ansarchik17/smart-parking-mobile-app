# Project Proposal: Smart Parking for a Business Center in Astana

**Live space availability, a route to the nearest free space, a guaranteed space on entry, and in-app payment for one pilot parking lot.**

## 1. Project Information
- **Project title:** Smart Parking Mobile App
- **Team members:** Ansar Keles - backend and architecture, Bigali Nugmash - frontend and machine learning
- **Supervisor:** Askar Khaimuldin
- **Repository:** https://github.com/bgl96395/smart-parking-mobile-app
- **Task tracker:** https://bigali.youtrack.cloud/projects/SPM

## 2. Problem Statement
Drivers visiting business centers in Astana often cannot know whether a parking space is free when they arrive. Existing map services show availability that may be outdated, and the physical situation changes with snow, repairs, and temporary closures. "Free" can mean four different things: physically empty, usable, permitted for this driver, or confirmed by current data. Current solutions rarely show which of these they actually know.

Inside the lot, drivers lose time a second time: even when free spaces exist, the driver does not know where they are and circles the lot looking for one. When leaving, the driver has to pay in whatever way the site offers.

Parking operators have a related problem: they cannot easily see whether the occupancy data they publish is reliable, how far the number of free spaces has drifted from reality, or how much manual work is needed to keep it correct.

## 3. Target Users
- **Drivers:** visitors and employees who need a space in the business center's parking lot.
- **Parking operator (buyer):** the property manager or operator of one partner business center who is responsible for the lot, its data quality and guest experience.
- **Pilot users:** tenants, employees, and visitors of one partner business center.

## 4. Aim
To develop a mobile system for one pilot parking lot that shows the state of each space together with its source and freshness, guides the driver to the nearest free space, guarantees a free space to a driver who enters while the counter shows free spaces, and charges for the actual parking time through an external payment provider, while storing as little personal data as possible.

## 5. Objectives
1. Identify the availability problem and its frequency in one pilot business center through observation and interviews.
2. Compare existing solutions (2GIS, Yandex Maps, city parking services in Astana, local vendors such as Car ID, AULA.PASS, ParkWS, and international providers such as Parquery) against consistent criteria, focusing on data freshness, status transparency, guidance to a free space, and payment.
3. Define requirements, including the four space states, the counter, guarantee and reconciliation rules, the payment flow, and the acceptance criteria for each.
4. Design the architecture and select key technologies with justified alternatives.
5. Implement a prototype for one parking lot of 15–30 spaces: overhead space cameras, a gate camera, the driver app, the operator panel, and payment through a provider.
6. Evaluate per-space classification accuracy, gate counting accuracy, latency, reconciliation behaviour, payment correctness, and driver benefit against a defined baseline.

## 6. Proposed Solution

### 6.1 Driver app screens
1. **Map** with one point: the pilot parking.
2. **Parking scheme** of 15–30 spaces. Each space is colored by its state: *free*, *occupied*, *temporarily unavailable*, or *unknown*. The source and the time of the last update are shown.
3. **Route** to the nearest free space on the scheme.
4. **Entry and exit:** the driver marks entry in the app; on exit the driver sees the amount due and pays.
5. **Account** with a phone number and an SMS code. Name, car number, and trip history are not stored.

### 6.2 What the system does
- **Space detection:** cameras above each space detect occupancy about once per second. If a camera is not sure or cannot see the space, the status is *unknown*. If no fresh observation arrives, the status changes to *unknown*, not the last known value.
- **Free-space counter:** the system keeps the number of free and occupied spaces. The camera above the gate counts a car only when it crosses the entry or exit line, taking the direction into account.
- **Guarantee:** a driver who enters while the counter is above zero is guaranteed a free space. The guarantee covers the number of spaces, not a specific space.
- **Reconciliation:** every 10 seconds the counter is compared with the space cameras. If they differ by more than 2 spaces, the counter is set to the camera value and the difference is written to the log.
- **Payment:** parking time runs from the entry mark to exit and is charged at the parking's tariff. The payment is processed by an external provider; the system stores no cards and no card data.
- **Operator panel:** closing spaces with a reason (snow, repairs, other), corrections with a reason, action log, and a data quality report (share of unknown states, corrections, reconciliation adjustments, recognition confidence).

Advance bookings, barrier control, license plate recognition, and forecasting are deliberately excluded. Each of them creates operational obligations or personal-data processing that is not needed to test the core hypothesis.

## 7. Expected Outcomes
- A working prototype with measured classification quality across lighting and weather conditions where data is available, and measured gate counting accuracy.
- Evidence of how often the counter drifts from the cameras and how large the adjustments are.
- Evidence of how often drivers would have made unsuccessful searches, based on the baseline measurement.
- A working payment flow through a provider, with amounts checked against the tariff.
- A documented description of the data-trust model and the counter-guarantee model, which can be reused for expansion.

## 8. Project Scope

### In scope
- Mobile application for drivers (Android and iOS, one cross-platform codebase).
- Driver account with a phone number and SMS code; consent at sign-in; account deletion.
- Operator web interface for closures, corrections, the action log, and the data quality report.
- Backend for status processing, data freshness checks, the counter, reconciliation, parking sessions, payments, and logging.
- Occupancy detection from overhead cameras above each space, and entry/exit counting from one gate camera, with a documented permission for use.
- Payment through one external payment provider, using the provider's payment page.
- Pilot with one parking lot of 15–30 spaces at one partner business center and one responsible representative.
- Evaluation against the verification plan.

### Out of scope
- Advance bookings and quotas.
- Barrier control and license plate recognition.
- Storing the driver's name, car number, or trip history.
- Storing or processing card data.
- More than one parking lot, other cities, or commercial deployment.
- Forecasting of arrival-time availability.
- Corporate accounts, subscriptions, and loyalty programs.

### Assumptions
- The partner provides or allows overhead cameras above each space and a camera above the gate, with a suitable view and permission to process the images.
- The partner sets the tariff and has, or agrees to set up, a merchant contract with a payment provider through which pilot payments are made.
- The partner has a responsible person who confirms the reference state during evaluation and acts as the operator.
- Personal data is limited to the driver's phone number: the system processes space occupancy and line crossings, not license plates.

### Constraints
- Time until the pre-defense dates set by the department.
- Team of two people with limited hours per week.
- Site access, camera installation, and camera permissions depend on the partner.
- Real payments depend on the provider's onboarding, which requires a legal entity.

## 9. Competitive Positioning
The market already includes mature features: city apps with free-space information and in-app payment, access systems with license plate recognition, camera-based occupancy detection (e.g., Parquery), and guidance systems with per-space indicators. The project does not claim to be first in any of these categories. Its intended difference is narrower:
- an explicit data-trust model for one site, with unknown states shown to the driver and corrections recorded by the operator;
- a free-space counter that is reconciled with per-space cameras, with every adjustment logged, and a guarantee that is never given beyond the counter;
- minimal personal data: a phone number only, no car number, no trip history, no card data.

This positioning must be validated, not assumed. The comparison in `docs/03-systems_comparison/systems_comparison.md` should test whether existing apps actually show freshness and unknown states, guide drivers to a free space, and handle payment.

## 10. Engineering Complexity
- Classification of individual spaces from overhead images under varying lighting, snow, and partial occlusion.
- Handling of time-based staleness and loss of camera view.
- Counting line crossings at the gate with direction: cars that turn back, stop on the line, or follow each other closely.
- Keeping the counter correct over time: drift from counting errors, reconciliation with per-space detection, and unknown spaces.
- Giving guarantees correctly when several drivers mark entry at the same time.
- Payment consistency: the amount shown equals the amount charged, and a session is closed only on the provider's confirmed callback.
- Keeping personal data minimal while still having driver accounts.
- Keeping the displayed status consistent with the operator's closures and corrections.
