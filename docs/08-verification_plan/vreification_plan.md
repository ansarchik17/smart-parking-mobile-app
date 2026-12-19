# Verification and Evaluation Plan

## 1. Purpose
This plan defines how the team will show that the pilot system meets its requirements and whether it delivers the intended benefit: drivers get trustworthy availability information, reach a free space faster, can rely on the guarantee, and pay without problems; operators can see and correct the state of the lot.

The plan answers two questions:
1. **Does the system work correctly?** Measured through classification accuracy, gate counting accuracy, latency, reconciliation, the guarantee rule, payment correctness, and the handling of unknown states (technical evaluation).
2. **Does it help?** Measured through driver outcomes and operator effort compared with a baseline (usage evaluation).

**Requirements reference:** `docs/05-requirements/requirements.md`.
**Technology reference:** `docs/04-technology_comparison/technology_comparison.md`.

## 2. Evaluation Scope
- **Site:** one parking lot of one partner business center in Astana, 15–30 marked spaces with a camera above each space, and one gate camera.
- **Duration:** baseline period of 2 weeks, technical evaluation of 2 weeks, usage pilot of 2 weeks.
- **Conditions to cover:** daylight, night, dry surface, and snow cover where the lot is exposed to it. Winter conditions must be included, since public datasets do not cover them well.
- **Payments:** the provider's test mode during the technical evaluation; real payments during the usage pilot, once the merchant contract is in place.

## 3. Evaluation Stages

| Stage | Purpose | Data | Output |
|---|---|---|---|
| A. Public dataset check | Confirm the classifier works on a known benchmark | PKLot, CNRPark+EXT | Baseline accuracy, comparison with literature |
| B. Local dataset collection | Obtain images from the pilot cameras under real conditions | Images of the pilot spaces and gate, labeled by hand | Local training and test sets; recorded gate passes |
| C. Technical evaluation | Measure accuracy, false-free rate, gate counting, latency, reconciliation, guarantee, route, payment, and unknown-state behavior | Local test set, recorded passes, live streams, provider test mode | Results against NFR-01 – NFR-03, NFR-08, FR-27 – FR-34 |
| D. Baseline measurement | Record how drivers and operators handle parking without the system | Observation and logs, no system in use | Reference values for usage metrics |
| E. Usage pilot | Drivers use the app; operators use the panel | Anonymous app logs, action log, short driver survey | Usage metrics against baseline |

Stage D runs before the system is shown to drivers, so the baseline is not affected by the app.

## 4. Data Preparation

### 4.1 Labeling
- Each marked space is labeled as *occupied* or *free* in every labeled frame.
- A space is labeled *unusable* (and excluded from accuracy) when it is covered by snow, blocked, or not visible. These frames test the Unknown state instead.
- Two people label the same sample of at least 300 frames independently. Agreement is measured with Cohen's kappa; the target is κ ≥ 0.8. Disagreements are resolved by discussion and recorded.
- For the gate, each recorded pass is labeled as *entry*, *exit*, or *no crossing* (turn-back), with the time the line was crossed.

### 4.2 Dataset Split
- Training, validation, and test sets are split **by day**, not by random frames. Adjacent frames are almost identical, so a random split inflates results.
- The test set contains at least 3 full days that do not appear in training, including at least one snow day and one night.
- The validation set is used to tune the confidence threshold (FR-28), the smoothing window (FR-27), and the gate line position. The test set is used once, for the final result.

### 4.3 Sample Sizes
- Local training set: at least 5,000 labeled space-level samples across all conditions.
- Local test set: at least 1,000 space-level samples per condition group (daylight, night, snow).
- Gate: at least 200 labeled passes, including at least 20 turn-backs and 20 cases of cars following closely.
- If local collection falls short, state the gap in the report and do not extrapolate.

## 5. Technical Evaluation Metrics

| Metric | Definition | Target | Requirement |
|---|---|---|---|
| Per-space accuracy, daylight | Share of correctly classified spaces (excluding Unknown) | ≥ 90% | NFR-01 |
| Per-space accuracy, snow | Same, for snow-cover days | ≥ 85% | NFR-01 |
| False-free rate | Share of occupied spaces shown as Free, among all spaces shown as Free | ≤ 5% | NFR-01 |
| Unknown rate | Share of time a space is shown as Unknown | Reported, no fixed target | FR-28, FR-29 |
| Stale-data display | Stale data shown as current, measured by replaying a test feed with the camera disconnected | 0 occurrences later than 12 s after the last observation | FR-09 |
| Smoothing robustness | Injected single-frame errors that change the displayed state | 0 changes for errors shorter than 3 frames | FR-27 |
| Loss-of-view detection | Time from camera covering or moving to Unknown on all affected spaces | ≤ 10 s | FR-29 |
| Status latency | Time from physical change to app display (median) | ≤ 3 s | NFR-02 |
| Update interval | Time between classifications per space on the edge; time between reports per space at the backend | ≤ 2 s; ≤ 5 s | FR-26 |
| Gate counting accuracy | Share of labeled crossings counted once with the correct direction | ≥ 95% (proposed) | NFR-03 |
| False gate counts | Turn-backs counted as crossings | Reported; 0 in TS-16 runs | FR-30 |
| Reconciliation adjustments | Number of adjustments per day; mean and maximum difference before adjustment | Reported; trend over the pilot | FR-33 |
| Guarantee failures | Guaranteed drivers who reported no free space | Reported; target 0 | FR-25, FR-32 |
| Guarantees refused with free spaces | Entry marks without a guarantee while the cameras showed a free space | Reported | FR-32 |
| Route correctness | Share of test cases where the selected space has the shortest lane distance | 100% in TS-19 | FR-14 |
| Amount correctness | Share of test sessions where the amount equals the tariff calculation and the charged amount | 100% in TS-20 | FR-20, FR-22 |

**Why the false-free rate matters:** showing an occupied space as free is the most harmful error, because the route sends the driver to a space that is taken. Accuracy alone can hide this, so it is reported separately.

**Reporting rule:** report every detection metric for each condition group (daylight, night, snow). Do not report only the overall average, since an average can hide poor snow performance.

## 6. Baseline

### 6.1 Technical baseline
- **Simple baseline:** the classical model (histogram features with a linear classifier) from the technology comparison.
- **Majority baseline:** always predicting the most common state in the test set, to show the model learns something real.
- **Counter baseline:** the gate counter without reconciliation, replayed on the same days, to show how much reconciliation changes the error.

### 6.2 Usage baseline (Stage D)
Measured during 2 weeks before the app is introduced, using the same time windows as the usage pilot.

| Measure | How it is collected |
|---|---|
| Time from entering the lot to parking | Observation at the entrance and in the lot, sample of 30 arrivals |
| Number of drivers who searched and found no free space | Driver short form, sample of 30 arrivals |
| Time to pay on exit, if the site charges for parking today | Observation at the exit, sample of 30 departures |
| Operator time spent on parking questions and corrections | Operator's own log of time, per day |
| Number of guard calls or manual help requests about parking | Guard log |

## 7. Usage Evaluation

### 7.1 Driver outcomes
| Measure | Target | How it is collected |
|---|---|---|
| Successful parking (found a free space on the first try) | Higher than baseline by at least 20 percentage points | Optional question in the app after the entry mark, anonymous |
| Time from entering the lot to parking | Lower than baseline by at least 30% | Same method as baseline, same sample size |
| Unsuccessful searches (drove to a space that turned out occupied) | Lower than baseline | Same as above |
| Payment without problems | At least 95% of exit requests end in a confirmed payment without help | Anonymous session records and payment statuses |
| Driver trust in the status and the guarantee | At least 70% of respondents say they would rely on them | Short survey after 2 weeks |

**Note:** these targets are starting expectations for a pilot. They are not guaranteed. Report the actual results, including if they fall short. No measure needs a driver's identity or trip history: sessions are unlinked from accounts after payment (FR-24).

### 7.2 Operator outcomes
| Measure | Target | How it is collected |
|---|---|---|
| Time spent on parking questions and corrections | Lower than baseline | Operator log |
| Number of manual corrections needed per day | Reported; trend over the pilot | Action log (FR-42) |
| Reconciliation adjustments per day | Reported; trend over the pilot | Reconciliation records (FR-33) |
| Guard calls about parking | Lower than baseline | Guard log |

### 7.3 Operator usefulness check
After the pilot, the operator answers three questions: Would you use the data quality report? Would you pay for this in future? What would make you stop using it? The answers go into the report as qualitative evidence.

## 8. Test Scenarios

| ID | Scenario | Expected result | Linked requirements |
|---|---|---|---|
| TS-01 | Normal operation, all spaces visible | Statuses match labels within accuracy targets | FR-06, FR-26, NFR-01 |
| TS-02 | Space cameras disconnected for 60 seconds | All spaces show Unknown within 12 s; parking warning shown; reconciliation skipped and logged | FR-09, FR-10, FR-34 |
| TS-03 | Camera lens covered by a cloth | Affected spaces show Unknown within 10 s | FR-29 |
| TS-04 | Camera moved by 10 degrees | Affected spaces show Unknown or are flagged; no false Free | FR-29, FR-28 |
| TS-05 | Single-frame headlight flare | No status change | FR-27 |
| TS-06 | Operator closes two spaces for snow with reason | Spaces show Temporarily unavailable in the app within 5 s; reason visible; usable capacity reduced by 2 | FR-38, FR-12, FR-31 |
| TS-07 | Operator submits closure without reason | Submission rejected | FR-38 |
| TS-08 | Operator corrects a detected state | Correction shown in app; original value kept in log | FR-40, FR-42 |
| TS-09 | A driver account or an unauthenticated request opens the operator panel | Access denied | FR-37 |
| TS-10 | Operator idle for 15 minutes | Session expires | NFR-12 |
| TS-11 | Network lost on the phone for 1 minute | App shows timestamp, stale items as Unknown | FR-13 |
| TS-12 | Edge device loses internet for 10 minutes | No observations or gate events lost after reconnection; counter catches up | NFR-04 |
| TS-13 | Report for a chosen period | Report shows all values listed in FR-44 | FR-44 |
| TS-14 | Sign-in: correct code; wrong code; expired code; 5 wrong attempts; 4th code request in an hour; no consent | Only the correct code within 5 minutes with consent signs in; the limits apply | FR-01, FR-02, NFR-09 |
| TS-15 | Data inspection after a test day with entries, payments and an account deletion | No name, car number, trip history link, card data, or image files in the database, logs or storage | FR-03, FR-23, FR-24, FR-36, NFR-06 |
| TS-16 | Gate passes: entry, exit, turn-back before the line, stop on the line, two cars close together | Counter changes exactly as labeled; turn-backs not counted | FR-30, FR-31, NFR-03 |
| TS-17 | Counter shifted from the cameras by 3, then by 2 | Shift of 3 adjusted within 10 s and logged with both values; shift of 2 not adjusted | FR-33, FR-42 |
| TS-18 | One free space and two drivers mark entry at the same time; then zero free spaces; then gate camera disconnected | Exactly one guaranteed; then "not guaranteed" with the reason; then "not guaranteed, free spaces unknown" | FR-17, FR-18, FR-32 |
| TS-19 | Route on 10 fixed layout states; target taken while driving; no free space | Nearest by lane distance selected; new route within 5 s; message and no route | FR-14, FR-15, FR-16 |
| TS-20 | Exit and payment in the provider's test mode for a set of durations | Amounts match the tariff calculation and the charged amount; session closes after the callback; account link cleared | FR-20, FR-21, FR-22, FR-24 |
| TS-21 | Payment declined; payment cancelled; forged callback with a wrong signature; changed amount sent by the client | Session stays open and payment can be retried; forged callback rejected; amount unchanged | FR-21, NFR-08 |
| TS-22 | Operator corrects the counter with and without a reason | Without reason rejected; with reason applied at once and logged with old and new values | FR-41, FR-42 |
| TS-23 | Driver interface check: map marker, four states, source and time | Marker shows the counter; tester identifies the four states in at least 9 of 10 trials; every space shows source and time | FR-05, FR-07, FR-08 |
| TS-24 | Operator removes a closure | Space returns to its detected state within 5 s; usable capacity restored | FR-39, FR-31 |
| TS-25 | Driver deletes the account | No record contains the old phone hash; signing in again creates a new empty account | FR-04 |

Each scenario is run at least 3 times. Record the date, time, result, and any deviation.

## 9. Error Analysis
For every error in the technical evaluation:
- Record the condition (lighting, snow, occlusion, camera shift; for the gate, cars following closely or turning back).
- Classify space errors as false-free, false-occupied, or unknown-where-data-existed; classify gate errors as missed, doubled, or wrong direction.
- Note the most common cause in the test set.

The error analysis must be included in the report. It shows where the system fails, which is as important as the accuracy numbers.

## 10. Data Handling
- Camera images (space and gate) are used for labeling and evaluation only and are deleted after the evaluation period, as required by FR-36.
- Labels and metrics are stored without images.
- No license plates are recorded. Driver survey responses are anonymous.
- Drivers' phone numbers are stored only as keyed hashes; sessions are unlinked from accounts after payment; no card data is stored (NFR-06).
- Personal data is not transferred outside the Republic of Kazakhstan (NFR-07), except the phone number sent to the SMS provider and the payment handled by the payment provider, both stated in the consent text. This must be confirmed with the supervisor before collection starts.

## 11. Threats to Validity
- **Single site:** results may not transfer to other parking lots. This is stated as a limitation.
- **Short duration:** two weeks of snow may not represent a full winter.
- **Small driver sample:** 30 arrivals per period is enough for a pilot indication, not for statistical proof. Report confidence intervals where possible.
- **Labeling bias:** labels are made by the team, who also built the system. Mitigated by two-person labeling and the kappa check in Section 4.1.
- **Hawthorne effect:** drivers may behave differently when they know they are in a study. Mitigated by using the same collection method in baseline and pilot.
- **Drivers without the app:** without a barrier, cars without the app enter as usual; guarantee results hold only for the share of traffic observed in the pilot.

## 12. Reporting
The final report includes:
1. Technical results table for each condition group, with confidence intervals.
2. Comparison with the simple, majority and counter baselines.
3. Scenario test results (TS-01 to TS-25) with pass or fail.
4. Usage results compared with baseline, including the cases where targets were missed.
5. Error analysis and limitations.
6. Recommendations for the next version, including whether the requirements or targets should change.

Missed targets are reported as they are. They are a result, not a failure of the evaluation.

## 13. Timeline

| Week | Activity |
|---|---|
| 1–2 | Public dataset check (Stage A); begin local collection of space images and gate passes (Stage B) |
| 3–4 | Complete labeling; kappa check; define splits |
| 5–6 | Baseline measurement (Stage D); build and tune models on validation set; payment provider test mode connected |
| 7 | Technical evaluation on test set (Stage C); run scenarios TS-01 to TS-25 |
| 8–9 | Usage pilot (Stage E) with real payments |
| 10 | Analysis, error analysis, report writing |
