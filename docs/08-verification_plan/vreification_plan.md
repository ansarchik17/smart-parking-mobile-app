# Verification and Evaluation Plan

## 1. Purpose
This plan defines how the team will show that the pilot system meets its requirements and whether it delivers the intended benefit: drivers see honest information about free spaces, a driver who entered while the counter was above zero finds a space, payment on exit works without errors, and the operator can see and correct the data.

The plan answers two questions:
1. **Does the system work correctly?** Space classification (CNN vs. SVM), gate counting, counter and reconciliation, latency, Unknown handling, routing, sessions and payments (technical evaluation).
2. **Does it help?** Useless trips, search time, guarantee violations and operator effort compared with a baseline (usage evaluation). This is the thesis question.

**Requirements reference:** `docs/05-requirements/requirements.md`.
**Technology reference:** `docs/04-technology_comparison/technology_comparison.md`.
**Architecture reference:** `docs/06-architecture/architecture.md`.

## 2. Evaluation Scope
- **Site:** one pilot parking of one partner business center in Astana, 15–30 spaces, a camera above each space and one camera above the gate.
- **Duration:** baseline 2 weeks, technical evaluation 2 weeks, usage pilot 2 weeks.
- **Conditions to cover:** daylight, night, dry surface, snow. Winter conditions must be included, since public datasets do not cover them well.
- **Payments:** the provider's sandbox for automated and failure tests; real payments in the usage pilot.

## 3. Evaluation Stages

| Stage | Purpose | Data | Output |
|---|---|---|---|
| A. Public dataset check | Confirm the CNN and the SVM baseline work on a known benchmark | PKLot, CNRPark+EXT | Accuracy, comparison with literature |
| B. Local data collection | Images from the space cameras; video from the gate camera, under real conditions | Labeled space images; labeled gate passages | Local training and test sets |
| C. Technical evaluation | Accuracy, false-free rate, counting, reconciliation, latency, Unknown behaviour, scenarios TS-01 – TS-25 | Local test set, live streams, sandbox and small real payments | Results against NFR-01 – NFR-03 and the scenarios |
| D. Baseline measurement | How drivers and the operator manage without the system | Observation, short forms, guard log | Reference values for usage metrics |
| E. Usage pilot | Drivers use the app; the operator uses the panel | App logs, gate and counter logs, payment logs, action log, short driver survey | Usage metrics against the baseline |

Stage D runs before the app is shown to drivers, so the baseline is not affected by it.

## 4. Data Preparation

### 4.1 Labeling
- Each space image is labeled *occupied* or *free*. An image where the space is not visible (snow on the lens, darkness, obstruction) is labeled *unusable* and used to test the Unknown state, not accuracy.
- Two people label the same sample of at least 300 images independently. Agreement is measured with Cohen's kappa; target κ ≥ 0.8.
- Gate video: for each passage in the sample the true direction (in/out) and time are recorded. Passages where a car stops, reverses or turns before the line are labeled as "no crossing". Gate video is deleted after labeling.

### 4.2 Dataset split
- Training, validation and test sets are split **by day**, not by random frames, because adjacent frames are almost identical.
- The test set has at least 3 full days not used in training, including at least one snow day and one night.
- The validation set tunes the confidence threshold (FR-36) and the smoothing window (FR-35). The test set is used once.
- The CNN and the SVM baseline use exactly the same splits (FR-39).

### 4.3 Sample sizes
- Training: at least 5,000 labeled space images across all conditions.
- Test: at least 1,000 space images per condition group (daylight, night, snow).
- Gate counting: at least 300 passages, including at least 80 at night and 50 in snow, and at least 30 "no crossing" cases.
- If collection falls short, the gap is stated in the report and not extrapolated.

## 5. Technical Evaluation Metrics

### 5.1 Space detection and freshness

| Metric | Definition | Target | Requirement |
|---|---|---|---|
| Per-space accuracy, daylight | Correctly classified images (excluding Unknown) | ≥ 90% | NFR-01 |
| Per-space accuracy, night and snow | Same, for night and snow | ≥ 85% | NFR-01 |
| False-free rate | Occupied spaces shown as Free, among all shown as Free | ≤ 5% | NFR-01 |
| CNN vs. SVM | All metrics above for both models, per condition | Reported | FR-39 |
| Unknown rate | Share of time a space is Unknown, per space and per condition | Reported, no fixed target | FR-36, FR-37, FR-48 |
| Stale-data display | Stale data shown as current with a camera or the edge device disconnected | 0 cases after 10 s | FR-03, FR-07 |
| Smoothing robustness | Injected single-frame errors that change the displayed state | 0 | FR-35 |
| Loss-of-view detection | Time from covering a camera to Unknown | ≤ 10 s | FR-37 |
| Status latency | Physical change to app display (median) | ≤ 3 s | NFR-02 |
| Reading interval | Time between readings per space | ≤ 2 s | FR-34 |

**Why the false-free rate matters:** an occupied space shown as free sends the driver on a useless trip, which is what the system must reduce. It is reported separately from accuracy.

### 5.2 Counter, guarantee and reconciliation

| Metric | Definition | Target | Requirement |
|---|---|---|---|
| Gate counting accuracy | Passages counted once with the right direction | ≥ 98% daylight; ≥ 95% night and snow | NFR-03, FR-29 |
| False crossings | "No crossing" cases counted as a crossing | Reported (target 0) | FR-29 |
| Counter bounds | Counter below 0 or above open spaces | 0 | FR-30 |
| Reconciliation adjustments | Number per day and average size | Reported; trend over the pilot | FR-32 |
| Counter error | Mean absolute difference between counter and the true number of free spaces, sampled by hand | ≤ 1 space | FR-30, FR-32 |
| Guarantee violations | Guaranteed entries reported as "no free space found", confirmed by camera logs | 0 (≤ 1% of guaranteed entries as the fallback target) | FR-28, FR-31 |
| Entry matching | Entry marks matched to a gate event | ≥ 90%; unmatched reported | Architecture 7.2 |

### 5.3 Routing, sessions and payment

| Metric | Definition | Target | Requirement |
|---|---|---|---|
| Re-route time | Target becomes not Free → new target in the app | ≤ 5 s | FR-14 |
| Wrong route target | Routes whose target was Unknown or not Free when chosen | 0 | FR-12, FR-15 |
| Amount correctness | Sessions where the amount matches the tariff | 100% | FR-23 |
| Double charges | Sessions with more than one successful payment | 0 | FR-27 |
| Payment-to-"Paid" time | Provider confirmation → "Paid" in the app | ≤ 5 s | FR-25 |
| Failed payments | Share of payment attempts that fail, by reason | Reported | FR-26, FR-48 |
| Personal data | Fields with name, plate or trip history in the database or API | 0 | FR-18, NFR-06 |

**Reporting rule:** every metric is reported per condition group (daylight, night, snow), not only as an overall average.

## 6. Baseline

### 6.1 Technical baseline
- **Classical baseline:** SVM on hand-crafted image features (FR-39).
- **Majority baseline:** always predicting the most common state.
- **Counter without reconciliation:** the counter error is also computed for the gate counter alone, to show what reconciliation adds.

### 6.2 Usage baseline (Stage D)
Measured for 2 weeks before the app is introduced, in the same time windows as the usage pilot.

| Measure | How it is collected |
|---|---|
| **Useless trips:** drivers who came and found no usable space | Short form at the entrance or exit, at least 30 arrivals |
| Drivers who entered and searched for a space for more than 3 minutes | Same form |
| Time from arrival at the building to parking | Same form or observation |
| Time from returning to the car to having paid | Observation, 20 exits |
| Operator time spent on availability questions and corrections | Operator's own log, per day |
| Guard calls or requests for help about parking | Guard log |

## 7. Usage Evaluation

### 7.1 Driver outcomes
| Measure | Target | How it is collected |
|---|---|---|
| **Useless trips** (came, found no usable space) | At least 30% fewer than the baseline | Short form + app logs |
| Trips not made because the app showed "no free spaces" or "unknown" | Reported | App logs + optional question |
| Guaranteed drivers who parked without searching | ≥ 95% | App logs + optional question |
| Time from arrival to parking | At least 30% lower than the baseline | Short form |
| Re-routes per trip | Reported | App logs |
| Time to pay on exit | Lower than the baseline | Observation |
| Driver trust in the status | At least 70% would rely on it | Survey after 2 weeks |

These targets are starting expectations for a pilot, not guarantees. Actual results are reported, including if they fall short.

### 7.2 Operator outcomes
| Measure | Target | How it is collected |
|---|---|---|
| Time spent on availability questions and corrections | Lower than the baseline | Operator log |
| Corrections per day (space and counter) | Reported; trend | Action log (FR-47) |
| Reconciliation adjustments per day | Reported; trend | Reconciliation log |
| Guarantee violation reports and time to react | Reported | Panel and action log |

### 7.3 Operator usefulness check
After the pilot, the operator answers: Do you use the quality report? Would you pay for this in future? What would make you stop using it?

## 8. Test Scenarios

| ID | Scenario | Expected result | Linked requirements |
|---|---|---|---|
| TS-01 | Normal operation, all cameras working | States and summary match the labels within the accuracy targets | FR-02, FR-04, FR-34, NFR-01 |
| TS-02 | Edge device disconnected for 60 s | Summary "unknown" and all spaces Unknown within 12 s; no route | FR-03, FR-07, FR-15 |
| TS-03 | One space camera covered | That space Unknown within 10 s; others unchanged | FR-37 |
| TS-04 | One space camera moved or dark at night | Space Unknown or still correct; never a false Free | FR-36, FR-37 |
| TS-05 | Single-frame headlight flare | No state change | FR-35 |
| TS-06 | Operator closes two spaces for snow with a reason | Spaces Temporarily unavailable within 5 s; reason visible; counter adjusted | FR-09, FR-43 |
| TS-07 | Closure without a reason | Rejected | FR-43 |
| TS-08 | Operator corrects a space state | Correction shown in the app; detected value kept in the log; expires after 15 min | FR-45, FR-47 |
| TS-09 | Operator without assignment opens the parking | Access denied | FR-41 |
| TS-10 | Operator idle for 15 minutes | Session expires | NFR-12 |
| TS-11 | Phone network lost for 1 minute | App shows the age; items older than 10 s Unknown | FR-10 |
| TS-12 | Edge device loses internet for 10 minutes while cars pass the gate | No gate events lost; counter correct after reconnect | NFR-04, FR-30 |
| TS-13 | Quality report for a period | Shows Unknown share, corrections, discrepancies, violations, failed payments | FR-48 |
| TS-14 | Target space becomes occupied while driving | New target within 5 s with a message; if none left, "no free spaces" | FR-14 |
| TS-15 | No Free spaces; only Unknown spaces left | "No free spaces", no route, in both cases | FR-13, FR-15 |
| TS-16 | Sign-in with SMS code; wrong code; 3 wrong codes | Correct code accepted; wrong rejected; 5-minute wait | FR-16 |
| TS-17 | Entry mark with counter 5 and with counter 0; mark from 500 m away | "Space guaranteed" / "No guarantee"; matched gate event stored; button disabled far away | FR-20, FR-21, FR-31 |
| TS-18 | Sessions of 10 min, 1 h 15 min, 2 h 10 min | 0 ₸, 500 ₸, 1 000 ₸ (Section 3.6 of the requirements) | FR-23 |
| TS-19 | Successful real payment of a small amount | Paid → "Paid" and receipt within 5 s; session unlinked from the account | FR-24, FR-25, FR-18 |
| TS-20 | Declined sandbox payment; repeated request; double tap; duplicated webhook | "Payment failed, amount due"; exactly one successful charge after retry | FR-26, FR-27, NFR-09 |
| TS-21 | Guaranteed driver reports "no free space found" | Report in the operator panel within 5 s and in the quality report | FR-28 |
| TS-22 | Inspection of database and API after a test day; account deletion | No names, plates, trip history or images; phone removed after deletion | FR-18, FR-19, FR-38, NFR-06 |
| TS-23 | 50 recorded gate passages, including stops before the line, reversing, and two cars close together | Counted passages and directions match the labels; no count for "no crossing" | FR-29, NFR-03 |
| TS-24 | Reconciliation with injected differences of 2 and 3; 5 of 20 spaces Unknown | 2 kept; 3 adjusted within 10 s and logged; with 25% Unknown skipped and logged | FR-32, FR-33 |
| TS-25 | Operator corrects the counter with and without a reason | Without reason rejected; with reason applied and logged with the old value | FR-46, FR-47 |

Each scenario is run at least 3 times. Date, time, result and any deviation are recorded.

## 9. Error Analysis
For every error in the technical evaluation:
- Record the condition (lighting, snow, camera angle, two cars at the gate).
- Classify space errors as false-free, false-occupied, or Unknown where data existed; gate errors as missed, double counted, or wrong direction.
- Link each reconciliation adjustment to its cause where possible (gate error, space camera error, car in transit for long).
- Note the most common cause.

## 10. Data Handling
- Camera images and gate video are used for labeling and evaluation only and deleted after the evaluation period (FR-38).
- In operation, frames are processed in memory; no images, no plates.
- Drivers give consent at sign-up. Only the phone number and the current session are linked to a person; paid sessions are unlinked (FR-18).
- Survey responses are anonymous.
- Personal data stays in the Republic of Kazakhstan (NFR-07), confirmed with the supervisor before collection.
- Card data is handled only by the provider (NFR-08).

## 11. Threats to Validity
- **Single site:** results may not transfer to other parkings.
- **Short duration:** two weeks of snow may not represent a full winter.
- **Small driver sample:** 30 arrivals per period is an indication, not statistical proof. Confidence intervals are reported where possible.
- **Labeling bias:** mitigated by two-person labeling and the kappa check.
- **Self-reported violations:** a driver may not report a guarantee violation; camera and counter logs are checked for each guaranteed entry as a second source.
- **Hawthorne effect:** mitigated by the same collection method in baseline and pilot.

## 12. Reporting
The final report includes:
1. Detection results per condition, with confidence intervals, for the CNN and the SVM.
2. Gate counting, counter error with and without reconciliation, guarantee violations.
3. Routing, session and payment metrics.
4. Scenario results (TS-01 to TS-25) with pass or fail.
5. Usage results compared with the baseline, with the useless-trip result first.
6. Error analysis and limitations.
7. Recommendations for the next version.

Missed targets are reported as they are.

## 13. Timeline

| Week | Activity |
|---|---|
| 1–2 | Public dataset check (Stage A); cameras installed; begin local collection (Stage B) |
| 3–4 | Labeling of space images and gate passages; kappa check; splits |
| 5–6 | Baseline measurement (Stage D); train CNN and SVM; tune gate counter and thresholds |
| 7 | Technical evaluation (Stage C); scenarios TS-01 to TS-25; sandbox and small real payments |
| 8–9 | Usage pilot (Stage E) |
| 10 | Analysis, error analysis, report writing |
