# Smart Parking

Smart parking for one pilot parking lot of a business center in Astana: live state of every space from cameras, a route to the nearest free space, and payment in the app on exit.

> See which spaces are free right now, drive straight to the nearest one, and pay in the app for exactly the time you stayed.

**Status:** preparing a pilot at one partner business center.

---

## Contents

- [Problem](#problem)
- [Who it's for](#who-its-for)
- [App screens](#app-screens)
- [What the system does](#what-the-system-does)
- [Space statuses](#space-statuses)
- [Free-space counter and guarantee](#free-space-counter-and-guarantee)
- [Entry, exit and payment](#entry-exit-and-payment)
- [Personal data](#personal-data)
- [MVP features](#mvp-features)
- [Architecture](#architecture)
- [Business model](#business-model)
- [Pilot metrics](#pilot-metrics)
- [Risks and open questions](#risks-and-open-questions)
- [Roadmap](#roadmap)
- [Documents](#documents)
- [Team](#team)
- [Working with the repository](#working-with-the-repository)

---

## Problem

**Drivers** cannot know in advance whether there is a free space in the business center's parking lot. Inside the lot they circle looking for one, even when free spaces exist somewhere else. Map services show free-space numbers without saying how old the data is or admitting when there is no data at all.

**Parking operators** cannot see whether the occupancy data they publish is right, have no simple way to close spaces for snow removal or repairs, and do not measure how often the data is wrong.

**What people use today:** 2GIS and Yandex Maps, the city parking service, driving in and looking, asking security.

## Who it's for

| Segment | Who | What they get |
|---|---|---|
| Drivers | Visitors and employees of the pilot business center | Live state of every space, a route to the nearest free one, a guaranteed space on entry while the counter shows free spaces, payment in the app |
| Partner | Business center owner or parking operator | Live picture of the lot, closures and corrections with a reason, action log, data quality report, payments through a provider |

**Early adopters:** tenants, employees and visitors of one partner business center. During the pilot, a designated representative works on the parking side.

## App screens

1. **Map** with one point: the pilot parking.
2. **Parking scheme** of 15–30 spaces. Each space is colored by its state: free, occupied, temporarily unavailable, or unknown. The source and the time of the last update are shown.
3. **Route** to the nearest free space on the scheme.
4. **Entry and exit:** the driver marks entry in the app; on exit the driver sees the amount due and pays.
5. **Account** with a phone number and an SMS code. Name, car number and trip history are not stored.

The operator works in a separate **web panel**: closing spaces with a reason, corrections with a reason, action log, data quality report.

## What the system does

- **Space detection.** Cameras above each space detect whether it is occupied about once per second. If a camera is not sure or cannot see the space, the status is "unknown".
- **Free-space counter.** The counter keeps the number of free and occupied spaces. The camera above the gate counts a car only when it crosses the entry or exit line, and uses the direction to tell entry from exit.
- **Guarantee.** A driver who enters while the counter is above zero is guaranteed a free space. The guarantee covers the number of spaces, not a specific space.
- **Reconciliation.** Every 10 seconds the counter is compared with the space cameras. If they differ by more than 2 spaces, the counter is set to the camera value and the difference is written to the log.
- **Payment.** Parking time runs from the entry mark to exit and is charged at the parking's tariff. The payment is processed by an external payment provider; the system stores no cards and no card data.
- **Operator panel.** Closing spaces with a reason, corrections with a reason, action log, data quality report.

## Space statuses

| Status | Meaning |
|---|---|
| Free | A fresh camera observation shows the space is empty |
| Occupied | A fresh camera observation shows a vehicle in the space |
| Temporarily unavailable | The operator closed the space (snow, repairs, other reason) |
| Unknown | The camera is not sure, cannot see the space, or the data is stale |

Each status always shows its **source** (camera / operator / system) and **last update time**. If no fresh observation arrives within the freshness limit (10 seconds, proposed), the space switches to "Unknown". An old value is never shown as current.

## Free-space counter and guarantee

```
 Gate camera                Counter                    Space cameras
 (entry / exit line)        free / occupied            (one view per space)
        |                         |                            |
        |  car crosses entry →    |                            |
        |------------------------>|  occupied +1, free −1      |
        |  car crosses exit ←     |                            |
        |------------------------>|  occupied −1, free +1      |
        |                         |                            |
        |                         |<---- every 10 s: compare --|
        |                         |  difference > 2 → set to cameras,
        |                         |  write to the log
```

- The guarantee is decided when the driver marks entry: if the counter shows at least one free space, the driver is guaranteed one.
- The guarantee is about **how many** spaces are free, not **which** one. The route points to the nearest free space but does not reserve it.
- The system never gives more guarantees than the counter has free spaces.
- If the gate camera is unavailable, the counter is shown as unknown and no guarantees are given.

## Entry, exit and payment

1. At the gate the driver taps **"I'm entering"**. The app shows the entry time and whether a free space is guaranteed.
2. The driver follows the route to the nearest free space.
3. When leaving, the driver taps **"I'm leaving"**. The app shows the time parked and the amount at the parking's tariff.
4. The driver pays on the payment provider's page. Card details are entered only there.
5. The session closes when the provider confirms the payment.

## Personal data

- The account is a phone number confirmed by an SMS code. Consent is collected at sign-in.
- The system does not ask for or store the driver's name or car number, and keeps no trip history: after payment, the parking session is unlinked from the account.
- License plates are not read. Camera images are processed on site and not stored.
- Card data never enters the system.
- Personal data is stored on servers in Kazakhstan.

## MVP features

### Driver

- [ ] Sign in with phone number and SMS code
- [ ] Map with the pilot parking and the free-space counter
- [ ] Parking scheme with four space states, source and update time
- [ ] Route to the nearest free space
- [ ] Entry mark with the guarantee shown
- [ ] Exit: time parked and amount at the tariff
- [ ] Payment through the payment provider
- [ ] Delete account

### Parking operator

- [ ] Live overview: spaces, counter, camera health
- [ ] Close and reopen spaces with a required reason
- [ ] Correct a space state or the counter with a required reason
- [ ] Action log, including automatic counter adjustments
- [ ] Data quality report

### Platform

- [ ] Per-space occupancy detection from overhead cameras
- [ ] Entry and exit counting from the gate camera, with direction
- [ ] Counter reconciliation with the cameras every 10 seconds
- [ ] Payment provider integration with server-side confirmation
- [ ] Stale data shown as "unknown" in the backend and in the app

## Architecture

> Draft, to be refined during development. Details: [docs/06-architecture/architecture.md](docs/06-architecture/architecture.md).

```
┌──────────────────┐   ┌──────────────────┐
│ Driver mobile    │   │ Operator         │
│ app              │   │ web panel        │
└────────┬─────────┘   └────────┬─────────┘
         │   HTTPS / WebSocket  │
         └──────────┬───────────┘
            ┌───────▼────────┐
            │  Backend API   │── payment provider
            │  (Kazakhstan)  │── SMS provider
            │                │
            └───┬────────▲───┘
                │        │ statuses, gate events
        ┌───────▼──┐  ┌──┴─────────────────────┐
        │ Database │  │ Edge device at the site │
        │          │  │ space cameras → states  │
        └──────────┘  │ gate camera → crossings │
                      └─────────────────────────┘
```

**Core backend modules:**

- **Status engine:** current state of every space, source, update time, staleness rule.
- **Counter and reconciliation:** free and occupied counts from gate events, comparison with the cameras every 10 seconds.
- **Sessions and guarantees:** entry mark, guarantee decision, exit, amount at the tariff.
- **Payments:** creating a payment at the provider, confirming it by the provider's callback.
- **Auth:** phone and SMS code for drivers, login and password for operators.
- **Closures and corrections:** operator actions with a required reason.
- **Audit and reports:** action log and data quality report.

## Business model

Not part of the pilot evaluation. Options after the pilot: a commission on each paid parking session, or a monthly fee for the operator panel and data quality reports. Parking payments themselves go to the parking owner and are not the platform's revenue.

## Pilot metrics

| Group | Metric |
|---|---|
| Detection quality | Per-space accuracy, share of occupied spaces shown as free, share of time in "unknown" |
| Counter quality | Gate counting accuracy, number and size of reconciliation adjustments |
| Guarantee | Guaranteed drivers who found no free space |
| Convenience | Time from entering the lot to parking; time to pay on exit |
| Payment | Share of sessions paid without problems; amount matches the tariff |
| Operator effort | Corrections per day, time spent on parking questions |

## Risks and open questions

- **Cameras above each space.** 15–30 overhead cameras plus a gate camera must be installed or made available by the partner.
- **Counter accuracy.** Turn-backs at the gate, cars close together and cars that do not park change the counter; reconciliation limits the error, but it must be measured.
- **No barrier.** Cars without the app can still enter, so the guarantee holds only as far as the counter is right.
- **Real payments.** A payment provider needs a merchant contract, most likely through the partner.
- **Unpaid exits and forgotten entry marks.** Rules have to be agreed with the partner.
- **Personal data.** Phone numbers are personal data: consent, minimal storage and hosting in Kazakhstan.
- **Winter.** Snow and low light reduce detection accuracy; the system must show "unknown" rather than guess.

## Roadmap

1. **Pilot preparation:** agree on the cameras, the tariff and the payment provider with the partner; survey the lot.
2. **MVP:** scheme with statuses, operator panel, counter and reconciliation.
3. **Route, entry and payment:** route to the nearest free space, entry mark with the guarantee, payment on exit.
4. **Pilot:** launch at one business center, collect metrics.
5. **After the pilot:** decide the business model, consider more parking lots and forecasting.

## Documents

| # | Document |
|---|---|
| 1 | [Proposal](docs/01-proposal/proposal.md) |
| 2 | [Literature review](docs/02-literature_review/literature_review.md) |
| 3 | [Existing systems comparison](docs/03-systems_comparison/systems_comparison.md) |
| 4 | [Technology comparison](docs/04-technology_comparison/technology_comparison.md) |
| 5 | [Requirements](docs/05-requirements/requirements.md) |
| 6 | [Architecture](docs/06-architecture/architecture.md) |
| 7 | [Project management and risks](docs/07-project_management_and_risks/project_management_and_risks.md) |
| 8 | [Verification plan](docs/08-verification_plan/vreification_plan.md) |
| — | [Prototype screens](docs/ux-prototype/prototype.md) |

## Team

| Member | Responsibilities |
|---|---|
| **Ansar** | Backend, system architecture |
| **Bigali** | Frontend, machine learning |

## Working with the repository

- Pull the latest changes before starting work: `git pull`.
- Everyone works in their own branch; changes reach `main` through pull requests.
