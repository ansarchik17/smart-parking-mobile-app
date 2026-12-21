# Existing Systems Comparison

## 1. Purpose and Method
This comparison identifies what existing solutions already offer for finding a free parking space, entering, paying and leaving, and where a gap remains for a system at one pilot parking of a business center in Astana that shows per-space data with its source and time, keeps a free-space counter with a count guarantee, and takes payment without collecting the driver's identity.

**Method:** each system was reviewed through its official website, app store description, or published documentation. Where a feature is stated only by the vendor, it is marked **(vendor claim)**. Where it was tested directly, the date and method are given. Vendor claims are not independently verified. App ratings are taken from the stores and must be re-checked with the date before submission.

## 2. Systems Selected
Six systems were chosen to cover different approaches: a general map service, a city service, two local vendors, a camera-based specialist, and an international data platform.

1. **2GIS / Yandex Maps** (general map services with parking information)
2. **UIMS Parking** (city parking service, Astana)
3. **Parqour** (Kazakhstani parking management: payment, barrier, plate recognition)
4. **Car ID / AI Parking** (Kazakhstani platform with license plate recognition)
5. **Parquery** (camera-based occupancy detection, international)
6. **Parkopedia** (parking data and forecasting, international)

## 3. Comparison Criteria
1. **Free-space search:** does the driver see current free spaces before driving?
2. **Per-space state:** is each space shown separately?
3. **Source and time shown:** does it say where the data comes from and when it was updated?
4. **Unknown state:** does it distinguish "no data" from "free" or "full"?
5. **Route to a free space:** does it guide the driver to a specific free space?
6. **Guarantee after entry:** is a driver who entered promised a space?
7. **Payment in the app**.
8. **Data about the driver:** does it require a plate, name or keep a trip history?
9. **Operator control:** can the operator close spaces, correct data, see data quality?
10. **Presence in Astana or Kazakhstan** and **user rating** (app stores).

## 4. Comparison Table

| Criterion | 2GIS / Yandex Maps | UIMS Parking (Astana) | Parqour (KZ) | Car ID / AI Parking (KZ) | Parquery (intl.) | Parkopedia (intl.) | **Turaq (this project)** |
|---|---|---|---|---|---|---|---|
| 1. Free-space search | Parking locations; free spaces not stated | Number of free spaces (app description) | No | Not stated | Occupancy from cameras (vendor claim) | Current data with prediction (vendor claim) | Yes |
| 2. Per-space state | No | Not stated | No | No | Yes (vendor claim) | No | Yes, 4 states |
| 3. Source and time | Not stated | Not stated | — | Not stated | Not stated | Not stated | Yes, per space |
| 4. Unknown state | Not stated | Not stated | — | Not stated | Not stated | Not stated | Yes |
| 5. Route to a free space | To the parking | Not stated | No | No | No | To the parking | Yes, to the nearest free space, with re-routing |
| 6. Guarantee after entry | No | No | No | No | No | No | Yes, count guarantee |
| 7. Payment in app | No | Yes, parking sessions | Yes (vendor claim) | QR payment: Kaspi, Halyk | No | Varies | Yes, real payment via provider |
| 8. Driver data | — | To be checked | Plate (plate recognition) | Plate (plate recognition) | — | Not stated | Phone only; no name, plate or history |
| 9. Operator control | No | Not stated | Management dashboard (vendor claim) | Guest access, reports, API | Dashboards and API | Not applicable | Closures, corrections, action log, quality report |
| 10. Presence in KZ / rating | Yes / — | Yes, launched 14 September 2026 / to be checked | Yes / 2.2 Google Play, 3.7 App Store | Yes; Astana not stated / to be checked | Not stated / — | Not stated / — | Pilot at one site |

**Sources:** 2GIS and Yandex Maps apps; UIMS Parking app description and official announcement; Parqour App Store page (https://apps.apple.com/kz/app/parqour/id1612020104) and Google Play page; Car ID / AI Parking vendor website; Parquery and Parkopedia product materials. All vendor claims are unverified. The UIMS and Parkopedia entries in row 8 must be checked before submission.

## 5. Gap
Two groups of products exist, and neither covers the whole trip:
- **Search and map services** (2GIS, UIMS, Parkopedia) show where parkings are, and some show free spaces, but none clearly states the source and age of the data or what it shows when data is missing. None guides the driver to a specific free space, and none promises a space after entry.
- **Access and payment systems** (Parqour, Car ID) handle entry, payment and the barrier, but identify the car by its plate and do not help the driver find a free space before arriving. Parqour's low ratings suggest that the driver experience is a weak point.

The proposed system joins the two for one parking: **per-space states with source, time and "unknown"**, a **free-space counter with a count guarantee**, a route to the nearest free space, and payment on exit **without plates, names or trip history**.

This observation is based on public descriptions and store pages and has not been verified by direct testing. Direct tests of 2GIS, UIMS and Parqour at the pilot site, with dates, should be added before the pre-defense.

## 6. Limitations
- Vendor claims were not independently verified unless stated.
- Ratings and features change over time; review dates must be recorded.
- Local solutions such as ParkWS and P360 are not in the main table and can be added if tested.
- Booking of specific spaces was not evaluated because the chosen direction excludes it.
