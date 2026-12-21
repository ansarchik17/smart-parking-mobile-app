# Existing Systems Comparison

## 1. Purpose and Method
This comparison identifies what existing solutions already offer for finding a free parking space, entering, paying, and leaving, and where a gap remains for an honest availability system at one business center in Astana.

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
2. **Data freshness indication:** does it show when the data was last updated?
3. **Unknown-state handling:** does it distinguish "no data" from "free" or "full"?
4. **Route to a free space:** does it guide the driver to a specific free space?
5. **Entry by plate:** does a camera read the plate at entry and exit?
6. **Payment in the app:** can the driver pay for the stay in the app?
7. **Barrier control:** does payment open the barrier?
8. **Operator control:** can the operator correct data, close spaces, or resolve problem entries?
9. **Presence in Astana or Kazakhstan.**
10. **User rating** (app stores).

## 4. Comparison Table

| Criterion | 2GIS / Yandex Maps | UIMS Parking (Astana) | Parqour (KZ) | Car ID / AI Parking (KZ) | Parquery (intl.) | Parkopedia (intl.) |
|---|---|---|---|---|---|---|
| 1. Free-space search | Parking locations; free spaces not stated | Map shows the number of free spaces (app description) | No | Not stated | Occupancy from existing cameras (vendor claim) | Current data combined with prediction (vendor claim) |
| 2. Freshness shown | Not stated | Not stated | — | Not stated | Not stated | Not stated |
| 3. Unknown state | Not stated | Not stated | — | Not stated | Not stated | Not stated |
| 4. Route to a free space | Route to the parking, not to a space | Not stated | No | No | No | Route to the parking |
| 5. Entry by plate | No | Not stated | Yes (vendor claim) | Yes, plate recognition at entry | No | No |
| 6. Payment in app | No | Yes, parking sessions | Yes (vendor claim) | QR payment: Kaspi, Halyk | No | Varies |
| 7. Barrier control | No | Not stated | Yes (vendor claim) | Not stated | No | No |
| 8. Operator control | No | Not stated | Management dashboard (vendor claim) | Guest access, reports, API | Dashboards and API | Not applicable |
| 9. Presence in KZ | Yes | Yes, launched 14 September 2026 | Yes | Yes; Astana not stated | Not stated | Not stated |
| 10. Rating | — | To be checked | 2.2 Google Play, 3.7 App Store | To be checked | — | — |

**Sources:** 2GIS and Yandex Maps apps; UIMS Parking app description and official announcement; Parqour App Store page (https://apps.apple.com/kz/app/parqour/id1612020104) and Google Play page; Car ID / AI Parking vendor website; Parquery and Parkopedia product materials. All vendor claims are unverified.

## 5. Gap
Two groups of products exist, and neither covers the whole trip:
- **Search and map services** (2GIS, UIMS, Parkopedia) show where parkings are, and some show free spaces, but none clearly states how fresh the data is or what it shows when data is missing. None guides the driver to a specific free space.
- **Access and payment systems** (Parqour, Car ID) handle entry by plate, payment, and the barrier, but do not help the driver find a free space before arriving. Parqour's low ratings suggest that the driver experience is a weak point.

The proposed system joins the two for one site: **honest free-space information with freshness and "unknown"**, a route to the nearest free space, and a simple entry–payment–exit flow.

This observation is based on public descriptions and store pages only and has not been verified by direct testing. Direct tests of 2GIS, UIMS and Parqour at the pilot site, with dates, should be added before the pre-defense.

## 6. Limitations
- Vendor claims were not independently verified unless stated.
- Ratings and features change over time; the review dates must be recorded.
- Local solutions such as ParkWS and P360 are not in the main table and can be added if tested.
- Booking features were not evaluated because the chosen direction excludes booking.
