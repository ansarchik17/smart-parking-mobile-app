# Existing Systems Comparison

## 1. Purpose and Method
This comparison identifies what existing solutions already offer and where a gap remains for the final concept of the project: trustworthy per-space availability, a route to the nearest free space, a guaranteed space on entry, and in-app payment at one business center in Astana.

**Method:** each system was reviewed through its official website, app store description, or published documentation. Where a feature is stated only by the vendor, it is marked **(vendor claim)**. Where it was tested directly, the date and method are given. Vendor claims are not independently verified.

## 2. Systems Selected
Five systems were chosen to cover different approaches: a general map service, a city service, a local vendor, a camera-based specialist, and an international platform.

1. **2GIS / Yandex Maps** (general map services with parking information)
2. **UIMS Parking (city parking service, Astana)**
3. **Car ID / AI Parking** (Kazakhstani platform with license plate recognition)
4. **Parquery** (camera-based occupancy detection, international)
5. **Parkopedia** (parking data and forecasting, international)

## 3. Comparison Criteria
1. **Real-time availability:** does the system show current free spaces?
2. **Data freshness indication:** does it show when the data was last updated?
3. **Unknown-state handling:** does it distinguish "no data" from "free" or "full"?
4. **Reservation or guaranteed space:** can the user reserve a space in advance, or is a space promised on arrival?
5. **Payment for parking:** can the driver pay for parking through the system?
6. **Camera-based detection:** does the system use cameras for occupancy?
7. **Operator control:** can the operator correct data or mark closures?
8. **Local market presence:** is the system deployed in Astana or Kazakhstan?
9. **Route to a free space:** does the system guide the driver to a free space inside the lot?

## 4. Comparison Table

| Criterion | UIMS Parking (Astana) | Car ID / AI Parking (KZ) | ParkWS (KZ) | Parquery (intl.) | Parkopedia (intl.) | This project (planned) |
|---|---|---|---|---|---|---|
| 1. Real-time availability | Map app shows the number of free spaces (app description) | Not stated | Not stated | Occupancy detected from existing cameras (vendor claim) | Current data combined with prediction models (vendor claim) | State of each space from overhead cameras, plus a free-space counter from the gate camera |
| 2. Data freshness shown | Not stated | Not stated | Not stated | Not stated | Not stated | Source and update time on every state and on the counter |
| 3. Unknown-state handling | Not stated | Not stated | Not stated | Not stated | Not stated | "Unknown" when a camera is unsure, cannot see the space, or data is stale |
| 4. Reservation or guaranteed space | Not stated (sessions, subscriptions, permits) | Not stated | Not stated | Not stated | Not stated (forecasting described) | No reservation; a space is guaranteed to a driver who enters while the counter is above zero |
| 5. Payment for parking | Payment sessions (app description) | QR payment: Kaspi, Halyk (vendor claim) | QR payment (vendor claim) | Not stated | Not stated | Payment on exit in the app through an external provider; no card data stored |
| 6. Camera-based detection | Not stated | Yes, license plate recognition at entry | Yes, license plate recognition | Yes, occupancy from cameras | Not stated | Yes, occupancy per space and line crossings at the gate; no plate recognition |
| 7. Operator control | Not stated | Guest access, load and revenue reports, API integrations | Access lists, event log, local controller | Dashboards and API | Not applicable (data provider) | Closures and corrections with a reason, action log, data quality report |
| 8. Presence in Astana | Yes, launched 14 September 2026 | Kazakhstani platform; Astana not stated | Not stated | Not stated | Not stated | Pilot at one business center in Astana |
| 9. Route to a free space | Not checked | Not checked | Not checked | Not checked | Not checked | Route on the parking scheme to the nearest free space |

**Sources:** UIMS Parking app description and official announcement; Car ID / AI Parking and ParkWS vendor websites; Parquery and Parkopedia product materials. All vendor claims are unverified. The last column describes the planned system, not a tested product.

## 5. Gap
Based on the published descriptions of the reviewed systems, none of them clearly states how current its availability information is, or what it shows when the data is missing. The vendor materials describe free-space information but do not mention data freshness or an "unknown" status.

Payment for parking is already offered by local systems (UIMS Parking, Car ID, ParkWS), so payment alone is not a difference. The intended difference of the proposed system is the combination of per-space states with freshness and "unknown", a free-space counter that is reconciled with the cameras, and a guarantee that is never given beyond that counter.

These observations are based on public descriptions only and have not been verified by direct testing. They are the basis for the proposed system, which treats data freshness and unknown states as core features.

## 6. Limitations
- Vendor claims were not independently verified unless stated.
- Availability data changes over time; the test dates must be recorded.
- Local solutions (such as ParkWS and P360) are not in the main table and can be added if tested.
- Reservation features were not evaluated in detail because the final concept does not use advance bookings. Criterion 4 was checked only for reservation; whether any system promises a space on arrival was not checked separately.
- Criterion 9 (route to a free space inside the lot) was added with the final concept and has not been checked yet; it must be checked against the same sources before the next pre-defense.