# Project Management and Risks

## 1. Purpose
This document describes how the team organizes the work, who is responsible for what, the milestones and schedule, the dependencies, and the risks that could prevent the pilot from being completed or evaluated.

## 2. Team and Responsibilities

| Member | Role | Git branch | Main responsibilities |
|---|---|---|---|
| Ansar Keles | Backend and architecture | ansar-branch | System architecture, backend services, status logic, counter and reconciliation, parking sessions and guarantees, payment and SMS provider integration, database, hosting and personal-data handling, edge device integration |
| Bigali Nugmash | Frontend and machine learning | bigali-branch | Driver mobile app (map, scheme, route, entry and payment screens, sign-in), operator web interface, image collection, labeling, space classification model, gate counting model, evaluation and error analysis |
| Askar Khaimuldin | Supervisor | — | Reviews key deliverables, confirms decisions, provides feedback |
| [Partner representative] | Site contact (external) | — | Provides camera access, sets the tariff, holds the merchant contract, confirms reference states during evaluation, acts as the operator |

**Shared responsibilities:** both members take part in user interviews, pilot site visits, the requirements, and the final report. Each member reviews the other member's pull requests before merging.

**Individual contributions** are tracked through assigned YouTrack tasks and Git commits. Each member commits from their own account.

## 3. Git Repository and Task Tracking

**Repository:** https://github.com/bgl96395/smart-parking-mobile-app
**Task tracker:** https://bigali.youtrack.cloud/projects/SPM, task prefix DIP-

**Branching:**
- `main` is the reviewed baseline and contains only merged, reviewed work.
- Each task is developed in its own branch named after its YouTrack ID, for example `DIP-14-user-research`.
- Changes are merged through pull requests that reference the YouTrack task and describe how the work was checked.
- Each pull request is reviewed by the other team member before merging.

**Commit convention:** each commit starts with the task ID, for example `DIP-14: Add interview guide for drivers`.

**Traceability:** every YouTrack task has an assignee, an expected outcome, acceptance criteria, a deadline, and a link to its branch or pull request. A task is closed only when its acceptance criteria are met.

**Submission tags:** `pre-defense-1`, `pre-defense-2`, `final-pre-defense`. Tags are never moved or replaced after submission.

**Individual contributions:** each team member commits from their own account. Shared accounts are not used.

## 4. Scope Change: Final Concept
After M1 the team fixed the final concept of the product. Compared with the scope at M1, it adds:
- driver accounts with a phone number and SMS code (no name, car number or trip history stored);
- a map with the pilot parking and a route to the nearest free space;
- cameras above each space instead of one camera covering the area;
- a gate camera that counts entries and exits by line crossing with direction;
- a free-space counter, a guarantee for drivers who enter while it is above zero, and reconciliation with the cameras every 10 seconds;
- entry and exit marks in the app and real payment on exit through an external payment provider.

Bookings, barrier control and license plate recognition remain out of scope. All project documents were updated to the final concept. Following risk R7, the change must be recorded in YouTrack and confirmed with the supervisor.

## 5. Work Breakdown

Each task in YouTrack has a responsible person, an expected outcome, acceptance criteria, and a deadline.

| Epic | Scope | Lead |
|---|---|---|
| E1. Research and relevance | Interviews, observations, client discussion | Ansar Keles |
| E2. Literature and comparisons | Literature review, system and technology comparison | Both |
| E3. Requirements and architecture | Requirements, architecture, diagrams | Ansar Keles |
| E4. Prototype and interface design | Mockups of the driver screens and the operator panel | Bigali Nugmash |
| E5. Backend and integration | Status service, counter and reconciliation, sessions and guarantees, database, edge device integration | Ansar Keles |
| E6. Driver app and operator panel | Driver mobile app (map, scheme, route, entry, exit, sign-in), operator web interface | Bigali Nugmash |
| E7. Data and models | Image collection, labeling, training and validation of the space classifier and the gate counter | Bigali Nugmash |
| E8. Payments and sign-in | Payment provider integration, SMS provider integration, consent and account deletion | Ansar Keles |
| E9. Evaluation | Verification plan, baseline, scenarios, technical and usage evaluation | Both |
| E10. Project management | Repository, reviews, supervisor meetings, final report | Both |

## 6. Milestones

| Milestone | Target date | Deliverables | Git tag |
|---|---|---|---|
| M1. Pre-defense 1 | 24 October 2026 | Proposal, relevance evidence, literature review, comparisons, requirements, diagrams, prototype materials, verification plan, YouTrack board | pre-defense-1 |
| M2. Pre-defense 2 | [date set by department] | Documents updated to the final concept, local dataset collected, baseline measured, first model results, core of the app and backend implemented, payment provider test mode connected | pre-defense-2 |
| M3. Final pre-defense | [date set by department] | Working pilot with real payments, technical and usage evaluation, complete report | final-pre-defense |

**Note on M1:** the project guidelines require the repository to show analysis, design, planning, and supervision. A complete application is not required at this stage.

## 7. Process and Quality Rules
- `main` is the reviewed baseline. Work happens in task branches.
- Every change is submitted as a pull request with a description, the linked YouTrack task, and how it was checked.
- Each pull request is reviewed by the other team member before merging.
- The supervisor reviews significant changes at agreed checkpoints: after M1, after the scope change to the final concept, after the labeling protocol, after the first model results, and before M3.
- A task is marked complete only when its acceptance criteria are met.
- Commits are made regularly throughout the project, not in one batch before a pre-defense.
- Secrets (payment provider keys, SMS provider keys, the phone hash key) are never committed to the repository.

## 8. Dependencies

| Dependency | Needed for | Owner | Status |
|---|---|---|---|
| Access agreement with the partner | Camera access, site visits, baseline | Ansar Keles | Open |
| Cameras above each space and a gate camera | Image collection, classification, counter | Partner | Open |
| Merchant contract with a payment provider and the tariff | Real payments | Partner, with Ansar Keles | Open |
| SMS provider account | Driver sign-in | Ansar Keles | Open |
| Confirmed hosting location in Kazakhstan | Storage of phone numbers and other personal data | Ansar Keles with supervisor | Open |
| Local image collection and recorded gate passes | Training and test sets | Bigali Nugmash | Not started |
| Operator contact for closures and corrections | Operator panel testing | Partner | Open |
| Department confirmation of pre-defense dates | Milestones M2 and M3 | Supervisor | Open |

## 9. Risk Register

Likelihood and impact are each rated Low (1), Medium (2), or High (3). Priority = likelihood × impact.

| ID | Risk | Likelihood | Impact | Priority | Mitigation | Owner | Trigger / early warning |
|---|---|---|---|---|---|---|---|
| R1 | Partner does not grant camera or site access | Medium (2) | High (3) | 6 | Secure a signed agreement early; identify a second candidate site | Ansar Keles | No written agreement by the start of data collection |
| R2 | Cameras above each space cannot be installed or do not cover the spaces well enough | High (3) | High (3) | 9 | Check the mounting points on the first site visit; agree the camera set-up with the partner; reduce the number of spaces in scope, but not below 15 | Bigali Nugmash | Fewer than 15 spaces with a usable overhead view after the site visit |
| R3 | Classification accuracy under snow or at night is below target | High (3) | High (3) | 9 | Collect snow and night data early; use object detection as fallback (technology comparison, Decision 1); report honest results if targets are missed | Bigali Nugmash | Snow-day accuracy below 80% in validation |
| R4 | Not enough snow or night days during the project period | Medium (2) | Medium (2) | 4 | Start collection as early as access is granted; state the gap in the report instead of extrapolating | Bigali Nugmash | Fewer than 2 snow days collected by week 4 |
| R5 | Labeling takes longer than planned | High (3) | Medium (2) | 6 | Set up the labeling tool and protocol first; label in fixed daily batches; use the kappa check to limit rework | Bigali Nugmash | Fewer than 1,000 labeled samples by week 3 |
| R6 | Team member availability drops during the project | Medium (2) | High (3) | 6 | Keep documentation and code in the repository; each task has a clear owner and acceptance criteria | Both | Two consecutive YouTrack deadlines missed |
| R7 | Scope grows beyond the final concept (bookings, barrier control, plate recognition, more parking lots) | Medium (2) | High (3) | 6 | Keep the out-of-scope list in the proposal; new features require supervisor approval and a change entry in YouTrack | Both | New tasks outside the requirements list |
| R8 | Personal data rules not confirmed in time, blocking sign-in and data collection | Medium (2) | High (3) | 6 | Ask the supervisor for the rule and hosting decision early; store only the keyed hash of the phone number; collect occupancy-only images without license plates | Ansar Keles | Hosting decision not confirmed by M2 |
| R9 | Edge device hardware fails or is too slow for all cameras | Medium (2) | High (3) | 6 | Measure inference for all space cameras and the gate first; choose a device with known camera compatibility; add a second device if needed | Ansar Keles | Device cannot process all streams at 1 fps during setup |
| R10 | Drivers do not use the app enough for usage metrics | Medium (2) | Medium (2) | 4 | Place QR codes at the gate; recruit participants through the partner's tenant channels; report low usage as a finding | Both | Fewer than 10 entry marks in the first week of the pilot |
| R11 | Operator does not use the panel for closures and corrections | Low (1) | Medium (2) | 2 | Train the operator on site; keep the panel simple; record the effort in the operator log | Bigali Nugmash | No closures or corrections logged in the first two weeks |
| R12 | Progress is not reflected in Git and YouTrack, so it cannot be shown at defense | Medium (2) | Medium (2) | 4 | Weekly check of YouTrack and commits by both members; link every branch and pull request to its task | Both | Tasks in progress with no commits for more than one week |
| R13 | No merchant contract with a payment provider in time for the pilot | High (3) | High (3) | 9 | Start onboarding through the partner as early as possible; develop and test in the provider's test mode; if real payments are not possible, evaluate payment in test mode and state it in the report | Ansar Keles | No signed merchant contract by M2 |
| R14 | Gate counting accuracy below target (cars following closely, poor light) | Medium (2) | High (3) | 6 | Tune the line position and the tracker on recorded passes; reconciliation limits the drift; fallback to loops or light barriers (technology comparison, Decision 3) | Bigali Nugmash | Gate counting accuracy below 90% on recorded passes |
| R15 | Drivers without the app or without an entry mark break the guarantee | Medium (2) | Medium (2) | 4 | Show the counter and the guarantee honestly; measure guarantee failures; agree rules with the partner | Ansar Keles | Any guarantee failure reported in the first week |
| R16 | SMS delivery fails or is too slow for some operators' numbers | Low (1) | Medium (2) | 2 | Test with numbers of all main mobile operators in Kazakhstan; keep a second SMS provider as fallback | Ansar Keles | More than 5% of codes not delivered within 1 minute in testing |

**Highest priority risks:** R2 (cameras above each space), R3 (snow accuracy), R13 (merchant contract). These are reviewed at each supervisor checkpoint.

## 10. Risk Review
- Risks are reviewed every two weeks in the team meeting and recorded in YouTrack.
- A risk is closed when its trigger no longer applies or its mitigation is complete.
- New risks are added as soon as they are identified, with the same fields.

## 11. Communication
- Team meeting: once per week, 30 minutes, with a status update on each task.
- Supervisor meeting: every two weeks, plus the checkpoints listed in Section 7.
- Partner contact: as agreed in the access agreement; all decisions about site changes, the tariff and payments are recorded in YouTrack.
- Communication channel: [state the channel you use].

## 12. Assumptions
- The pilot site and its cameras are available for the full evaluation period.
- The partner sets the tariff and provides the merchant contract for real payments.
- The team has the same weekly availability throughout the project.
- Pre-defense dates after M1 are set by the department and will be confirmed.
