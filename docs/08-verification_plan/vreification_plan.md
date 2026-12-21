# Verification and Evaluation Plan

## 1. Purpose
This plan defines how the team will show that the pilot system meets its requirements and whether it delivers the intended benefit: drivers get honest availability information and make fewer useless trips, the entry–payment–exit flow works without errors, and operators can see and correct the state.

The plan answers two questions:
1. **Does the system work correctly?** Classification accuracy (CNN vs. SVM), latency, unknown-state handling, routing, plate recognition, sessions and payments (technical evaluation).
2. **Does it help?** Useless trips, search time, and operator effort compared with a baseline (usage evaluation). This is the thesis question.

**Requirements reference:** `docs/05-requirements/requirements.md`.
**Technology reference:** `docs/04-technology_comparison/technology_comparison.md`.
**Architecture reference:** `docs/06-architecture/architecture.md`.

## 2. Evaluation Scope
- **Site:** one parking area of one partner business center in Astana, 15–30 marked spaces.
- **Duration:** baseline period of 2 weeks, technical evaluation of 2 weeks, usage pilot of 2 weeks.
- **Conditions to cover:** daylight, night, dry surface, and snow cover. Winter conditions must be included, since public datasets do not cover them well.
- **Entry mode:** A (plate recognition) if the partner allows gate cameras, otherwise B (in-app check-in). The mode used is stated in the report.
- **Payments:** test mode only; no real money.

## 3. Evaluation Stages

| Stage | Purpose | Data | Output |
|---|---|---|---|
| A. Public dataset check | Confirm the CNN and the SVM baseline work on a known benchmark | PKLot, CNRPark+EXT | Accuracy, comparison with literature |
| B. Local dataset collection | Obtain images from the pilot camera under real conditions; collect gate images for plate reading (mode A) | Images of the pilot area and gates, labeled by hand | Local training and test sets |
| C. Technical evaluation | Accuracy, false-free rate, latency, unknown-state behavior, plate recognition, scenarios TS-01 – TS-21 | Local test set, live stream, test payments | Results against NFR-01, NFR-02, NFR-12, FR-42 – FR-44 and the scenarios |
| D. Baseline measurement | Record how drivers and operators manage without the system | Observation, short forms, guard log | Reference values for usage metrics |
| E. Usage pilot | Drivers use the app; operators use the panel | App logs, session and payment logs, operator log, short driver survey | Usage metrics against baseline |

Stage D runs before the system is shown to drivers, so the baseline is not affected by the app.

## 4. Data Preparation

### 4.1 Labeling
- Each marked space is labeled *occupied* or *free* in every labeled frame.
- A space is labeled *unusable* (and excluded from accuracy) when it is covered by snow, blocked, or not visible. These frames test the Unknown state instead.
- Two people label the same sample of at least 300 frames independently. Agreement is measured with Cohen's kappa; target κ ≥ 0.8.
- Gate images (mode A): the true plate text is typed for each passing vehicle in the sample. Gate images are deleted after labeling.

### 4.2 Dataset Split
- Training, validation, and test sets are split **by day**, not by random frames, because adjacent frames are almost identical.
- The test set contains at least 3 full days not in training, including at least one snow day and one night.
- The validation set tunes the confidence threshold (FR-43) and the smoothing window (FR-42). The test set is used once.
- The CNN and the SVM baseline use exactly the same splits (FR-47).

### 4.3 Sample Sizes
- Local training set: at least 5,000 labeled space-level samples across all conditions.
- Local test set: at least 1,000 space-level samples per condition group (daylight, night, snow).
- Plate reading test: at least 200 passages, including at least 50 at night.
- If local collection falls short, state the gap in the report and do not extrapolate.

## 5. Technical Evaluation Metrics

### 5.1 Occupancy and freshness

| Metric | Definition | Target | Requirement |
|---|---|---|---|
| Per-space accuracy, daylight | Share of correctly classified spaces (excluding Unknown) | ≥ 90% | NFR-01 |
| Per-space accuracy, night and snow | Same, for night and snow-cover data | ≥ 85% | NFR-01 |
| False-free rate | Share of occupied spaces shown as Free, among all spaces shown as Free | ≤ 5% | NFR-01 |
| CNN vs. SVM | All metrics above for both models, per condition | Reported | FR-47 |
| Unknown rate | Share of time a space is shown as Unknown | Reported, no fixed target | FR-43, FR-44, FR-39 |
| Stale-data display | Stale data shown as current with the camera disconnected | 0 occurrences after 30 s | FR-03, FR-08 |
| Smoothing robustness | Injected single-frame errors that change the displayed state | 0 for errors shorter than 3 frames | FR-42 |
| Loss-of-view detection | Time from covering or moving the camera to Unknown | ≤ 30 s | FR-44 |
| Status latency | Time from physical change to app display (median) | ≤ 3 s | NFR-02 |
| Update interval | Time between observations per space | ≤ 5 s | FR-41 |

**Why the false-free rate matters:** showing an occupied space as free sends the driver on a useless trip, which is exactly what the system must reduce. It is reported separately from accuracy.

### 5.2 Routing, entry, and payment

| Metric | Definition | Target | Requirement |
|---|---|---|---|
| Re-route time | Time from the target becoming not free to a new target in the app | ≤ 5 s | FR-15 |
| Wrong route target | Routes whose target was Unknown or not Free at the time of choice | 0 | FR-13, FR-16 |
| Plate recognition accuracy | Share of passages with the correct plate text, day and night | ≥ 90% | NFR-12 |
| Session matching | Share of exits matched to the correct open session | ≥ 95% (mode A) | FR-28 |
| Amount correctness | Sessions where the amount matches the tariff | 100% | FR-21 |
| Double charges | Sessions with more than one successful payment | 0 | FR-25 |
| Exit without payment | Barrier "open" for an unpaid session without an operator action | 0 | FR-30 |
| Payment-to-exit time | From provider confirmation to "exit allowed" and barrier "open" | ≤ 5 s | FR-23, FR-30 |

**Reporting rule:** report every metric per condition group (daylight, night, snow). Do not report only the overall average.

## 6. Baseline

### 6.1 Technical baseline
- **Classical baseline:** SVM on hand-crafted image features (FR-47).
- **Majority baseline:** always predicting the most common state in the test set.

### 6.2 Usage baseline (Stage D)
Measured during 2 weeks before the app is introduced, in the same time windows as the usage pilot.

| Measure | How it is collected |
|---|---|
| **Useless trips:** drivers who came to the parking and found no usable space | Short form at the entrance or exit, sample of at least 30 arrivals |
| Time from arrival at the building to parking | Same form or observation, same sample |
| Time to leave: from returning to the car to passing the exit | Observation, sample of 20 exits |
| Operator time spent on availability questions, corrections and exit problems | Operator's own log, per day |
| Guard calls or manual help requests about parking | Guard log |

## 7. Usage Evaluation

### 7.1 Driver outcomes
| Measure | Target | How it is collected |
|---|---|---|
| **Useless trips** (came, found no usable space) | Lower than baseline by at least 30% | Short form + app logs (route offered vs. "no free spaces" shown) |
| Trips not made because the app showed "no free spaces" or "unknown" | Reported | App logs + short optional question |
| Successful parking (the target or a re-routed space was usable on arrival) | Higher than baseline by at least 20 percentage points | App logs + short optional question |
| Time from arrival to parking | Lower than baseline by at least 30% | Short form, same sample size |
| Re-routes per trip | Reported | App logs |
| Time to leave | Lower than baseline | Observation |
| Driver trust in the status | At least 70% would rely on it | Short survey after 2 weeks |

**Note:** these targets are starting expectations for a pilot, not guarantees. Report the actual results, including if they fall short.

### 7.2 Operator outcomes
| Measure | Target | How it is collected |
|---|---|---|
| Time spent on availability questions, corrections and exit problems | Lower than baseline | Operator log |
| Manual corrections per day | Reported; trend over the pilot | Audit log (FR-38) |
| Problem sessions per day (no plate, failed payment, no exit) and time to resolve | Reported | Session log (FR-36) |
| Guard calls about parking | Lower than baseline | Guard log |

### 7.3 Operator usefulness check
After the pilot, the operator answers: Would you use the quality report? Would you pay for this in future? What would make you stop using it?

## 8. Test Scenarios

| ID | Scenario | Expected result | Linked requirements |
|---|---|---|---|
| TS-01 | Normal operation, all spaces visible | States and summary match labels within accuracy targets | FR-02, FR-05, FR-41, NFR-01 |
| TS-02 | Camera disconnected for 60 seconds | Summary shows "unknown" and all spaces Unknown within 30 s; route not offered | FR-03, FR-08, FR-16 |
| TS-03 | Camera lens covered | Affected spaces Unknown within 30 s | FR-44 |
| TS-04 | Camera moved by 10 degrees | Affected spaces Unknown or flagged; no false Free | FR-43, FR-44 |
| TS-05 | Single-frame headlight flare | No state change | FR-42 |
| TS-06 | Operator closes two spaces for snow with a reason | Spaces show Temporarily unavailable within 5 s; reason visible; summary updated | FR-10, FR-33 |
| TS-07 | Operator submits a closure without a reason | Rejected | FR-33 |
| TS-08 | Operator corrects a camera state | Correction shown in the app; original value kept in the log | FR-35, FR-38 |
| TS-09 | Operator without assignment opens the parking | Access denied | FR-31 |
| TS-10 | Operator idle for 15 minutes | Session expires | NFR-10 |
| TS-11 | Phone network lost for 1 minute | App shows the age; stale items Unknown | FR-11 |
| TS-12 | Edge device loses internet for 10 minutes | No observations or gate events lost | NFR-03 |
| TS-13 | Quality report for a period | Shows Unknown share, corrections, failed recognitions | FR-39 |
| TS-14 | Target space becomes occupied while driving | New target within 5 s, with a message; if none left, "no free spaces" | FR-15 |
| TS-15 | No free spaces; only Unknown spaces left | "No free spaces", no route, in both cases | FR-14, FR-16 |
| TS-16 | Driver signs in with SMS code; wrong code | Correct code accepted, wrong rejected; plate added | FR-17 |
| TS-17 | Entry and exit in mode A and in mode B | Session opens and closes with correct times; timer correct | FR-19, FR-20, FR-27, FR-28 |
| TS-18 | Sessions of 10 min, 1 h 15 min, 2 h 10 min | Amounts match the tariff ("2 h 10 min, 1 000 ₸") | FR-21 |
| TS-19 | Successful test payment | Paid → "exit allowed" in the app → "open" on the barrier screen within 5 s | FR-22, FR-23, FR-30 |
| TS-20 | Declined test payment; repeated request; duplicated webhook | "Payment failed, amount due"; no exit; exactly one successful charge after retry | FR-24, FR-25 |
| TS-21 | Plate not recognized at entry; failed payment at exit | Session in the operator list; operator enters plate or allows exit with a reason; action logged | FR-29, FR-36, FR-37, FR-38 |

Each scenario is run at least 3 times. Record the date, time, result, and any deviation.

## 9. Error Analysis
For every error in the technical evaluation:
- Record the condition (lighting, snow, occlusion, camera shift, dirty plate).
- Classify occupancy errors as false-free, false-occupied, or unknown-where-data-existed; plate errors as not read or misread.
- Note the most common cause.

The error analysis is part of the report: it shows where the system fails.

## 10. Data Handling
- Camera images are used for labeling and evaluation only and are deleted after the evaluation period (FR-46).
- Gate images are processed in memory in operation; labeled gate samples are deleted after evaluation. Only plate text is stored (NFR-05).
- Drivers who use sessions give consent at sign-up. Phones, plates and sessions are anonymized 90 days after the session (NFR-13, proposed).
- Survey responses are anonymous.
- Personal data stays in the Republic of Kazakhstan (NFR-06), confirmed with the supervisor before collection starts.
- Payments run only in test mode; no card data is stored (NFR-07).

## 11. Threats to Validity
- **Single site:** results may not transfer to other parking areas.
- **Short duration:** two weeks of snow may not represent a full winter.
- **Small driver sample:** 30 arrivals per period is a pilot indication, not statistical proof. Report confidence intervals where possible.
- **Labeling bias:** labels are made by the team. Mitigated by two-person labeling and the kappa check.
- **Hawthorne effect:** drivers may behave differently in a study. Mitigated by the same collection method in baseline and pilot.
- **Test-mode payments:** driver behaviour may differ when no real money is involved; stated as a limitation.

## 12. Reporting
The final report includes:
1. Technical results per condition group, with confidence intervals, for the CNN and the SVM.
2. Comparison with the majority baseline.
3. Routing, plate recognition, session and payment metrics.
4. Scenario results (TS-01 to TS-21) with pass or fail.
5. Usage results compared with baseline, with the useless-trip result first.
6. Error analysis and limitations.
7. Recommendations for the next version.

Missed targets are reported as they are.

## 13. Timeline

| Week | Activity |
|---|---|
| 1–2 | Public dataset check (Stage A); begin local collection (Stage B) |
| 3–4 | Complete labeling; kappa check; splits; gate sample (mode A) |
| 5–6 | Baseline measurement (Stage D); train CNN and SVM; tune on validation set |
| 7 | Technical evaluation (Stage C); scenarios TS-01 to TS-21; test payments |
| 8–9 | Usage pilot (Stage E) |
| 10 | Analysis, error analysis, report writing |
