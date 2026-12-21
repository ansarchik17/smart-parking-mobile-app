# Project Management and Risks

## 1. Purpose
This document describes how the team organizes the work, who is responsible for what, the milestones and schedule, the dependencies, and the risks that could prevent the pilot from being completed or evaluated.

## 2. Team and Responsibilities

| Member | Role | Git branch | Main responsibilities |
|---|---|---|---|
| Ansar Keles | Backend and architecture | ansar-branch | System architecture, backend services, status logic, free-space counter, guarantee and reconciliation, sessions, tariffs, real payment integration, database, partner agreements (cameras, merchant account), hosting and personal-data handling, edge device integration |
| Bigali Nugmash | Frontend and machine learning | bigali-branch | Driver mobile app (2GIS map, schematic, route, entry/exit and payment screens), operator web interface, image collection, labeling, CNN and SVM models, gate counter (detection, tracking, line crossing), evaluation and error analysis |
| Askar Khaimuldin | Supervisor | — | Reviews key deliverables, confirms decisions, provides feedback |
| [Partner representative] | Site contact (external) | — | Allows mounting of space cameras and the gate camera, signs the merchant agreement, confirms reference states during evaluation |

**Shared responsibilities:** both members take part in user interviews, pilot site visits, the requirements, and the final report. Each member reviews the other member's pull requests before merging.

**Individual contributions** are tracked through assigned YouTrack tasks and Git commits. Each member commits from their own account.

## 3. Git Repository and Task Tracking

**Repository:** https://github.com/ansarchik17/smart-parking-mobile-app
**Task tracker:** YouTrack project [insert link], task prefix DIP-

**Branching:**
- `main` is the reviewed baseline and contains only merged, reviewed work.
- Each task is developed in its own branch named after its YouTrack ID, for example `DIP-14-user-research`.
- Changes are merged through pull requests that reference the YouTrack task and describe how the work was checked.
- Each pull request is reviewed by the other team member before merging.

**Commit convention:** each commit starts with the task ID, for example `DIP-14: Add interview guide for drivers`.

**Traceability:** every YouTrack task has an assignee, an expected outcome, acceptance criteria, a deadline, and a link to its branch or pull request. A task is closed only when its acceptance criteria are met.

**Submission tags:** `pre-defense-1`, `pre-defense-2`, `final-pre-defense`. Tags are never moved or replaced after submission.

**Individual contributions:** each team member commits from their own account. Shared accounts are not used.

## 4. Work Breakdown

Each task in YouTrack has a responsible person, an expected outcome, acceptance criteria, and a deadline.

| Epic | Scope | Lead |
|---|---|---|
| E1. Research and relevance | Interviews, observations, client discussion | Ansar Keles |
| E2. Literature and comparisons | Literature review, system and technology comparison | Both |
| E3. Requirements and architecture | Requirements, architecture, diagrams | Ansar Keles |
| E4. Prototype and interface design | Mockups, driver app screens, operator panel design | Bigali Nugmash |
| E5. Backend and integration | Status service, counter and reconciliation, database, sessions, tariffs, real payments, edge device integration | Ansar Keles |
| E6. Driver app and operator panel | Driver mobile app with 2GIS map, schematic and route, entry/exit and payment screens; operator web interface with closures, corrections, log and report | Bigali Nugmash |
| E7. Data and model | Space image collection, labeling, CNN training, SVM baseline, gate counter on local video, validation | Bigali Nugmash |
| E8. Evaluation | Verification plan, baseline, scenarios, technical and usage evaluation | Both |
| E9. Project management | Repository, reviews, supervisor meetings, final report | Both |

## 5. Milestones

| Milestone | Target date | Deliverables | Git tag |
|---|---|---|---|
| M1. Pre-defense 1 | 24 October 2026 | Proposal, relevance evidence, literature review, comparisons, requirements, architecture and diagrams, prototype materials, verification plan, YouTrack board | pre-defense-1 |
| M2. Pre-defense 2 | [date set by department] | Local dataset collected, baseline measured, first model results, core of the app implemented: map, schematic, route, counter and reconciliation, sessions, sandbox payments | pre-defense-2 |
| M3. Final pre-defense | [date set by department] | Working pilot, technical and usage evaluation, complete report | final-pre-defense |

**Note on M1:** the project guidelines require the repository to show analysis, design, planning, and supervision. A complete application is not required at this stage.

## 6. Process and Quality Rules
- `main` is the reviewed baseline. Work happens in task branches.
- Every change is submitted as a pull request with a description, the linked YouTrack task, and how it was checked.
- Each pull request is reviewed by the other team member before merging.
- The supervisor reviews significant changes at agreed checkpoints: after M1, after the labeling protocol, after the first model results, and before M3.
- A task is marked complete only when its acceptance criteria are met.
- Commits are made regularly throughout the project, not in one batch before a pre-defense.

## 7. Dependencies

| Dependency | Needed for | Owner | Status |
|---|---|---|---|
| Access agreement with the partner | Camera mounting, site visits, baseline | Ansar Keles | Open |
| Space cameras (15–30) and gate camera mounted, with power and network | Image collection, classification, counting | Partner with the team | Open |
| Merchant agreement between the partner and the payment provider | Real payments | Partner, Ansar Keles | Open |
| Confirmed hosting location in Kazakhstan | Storage of any personal data | Ansar Keles with supervisor | Open |
| Local image collection | Training and test sets | Bigali Nugmash | Not started |
| Operator contact for corrections | Operator panel testing | Partner | Open |
| Department confirmation of pre-defense dates | Milestones M2 and M3 | Supervisor | Open |

## 8. Risk Register

Likelihood and impact are each rated Low (1), Medium (2), or High (3). Priority = likelihood × impact.

| ID | Risk | Likelihood | Impact | Priority | Mitigation | Owner | Trigger / early warning |
|---|---|---|---|---|---|---|---|
| R1 | Partner does not grant site access or camera mounting | Medium (2) | High (3) | 6 | Secure a signed agreement before M1; identify a second candidate site | Ansar Keles | No written agreement by mid-October |
| R2 | Cost or mounting of 15–30 space cameras is not possible | Medium (2) | High (3) | 6 | Low-cost PoE cameras; start with the minimum of 15 spaces; agree mounting points on the first visit | Ansar Keles | No mounting plan after the first site visit |
| R3 | Classification accuracy under snow or at night is below target | High (3) | High (3) | 9 | Collect snow and night data early; low confidence → Unknown; report honest results if targets are missed | Bigali Nugmash | Snow-day accuracy below 80% in validation |
| R4 | Not enough snow or night days during the project | Medium (2) | Medium (2) | 4 | Start collection as soon as cameras are installed; state the gap instead of extrapolating | Bigali Nugmash | Fewer than 2 snow days by week 4 |
| R5 | Labeling takes longer than planned | High (3) | Medium (2) | 6 | Labeling tool and protocol first; fixed daily batches; kappa check | Bigali Nugmash | Fewer than 1,000 labeled samples by week 3 |
| R6 | Team member availability drops | Medium (2) | High (3) | 6 | Documentation and code in the repository; every task has an owner and acceptance criteria | Both | Two consecutive YouTrack deadlines missed |
| R7 | Scope grows again (booking, plate recognition, barrier, several parkings) | Medium (2) | High (3) | 6 | Keep them on the out-of-scope list; new features need supervisor approval and a change entry in YouTrack | Both | New tasks outside the requirements list |
| R8 | Personal data rules or hosting not confirmed in time | Medium (2) | High (3) | 6 | Store only phone numbers; no names, plates, history or images; consent at sign-up; hosting decision with the supervisor | Ansar Keles | Hosting decision not confirmed by M2 |
| R9 | Edge device fails or cannot handle all camera streams | Low (1) | High (3) | 3 | Test with all streams before installation; read space cameras at 1 fps; spare device if budget allows | Ansar Keles | Device drops frames during setup |
| R10 | Drivers do not use the app enough | Medium (2) | Medium (2) | 4 | QR codes at the site; recruit through the partner's tenant channels; report low usage as a finding | Both | Fewer than 10 sessions in the first pilot week |
| R11 | Operator does not use the panel | Low (1) | Medium (2) | 2 | Train the operator on site; keep the panel simple | Bigali Nugmash | No closures or corrections logged in two weeks |
| R12 | Progress not visible in Git and YouTrack | Medium (2) | Medium (2) | 4 | Weekly check; link every branch and pull request to its task | Both | Tasks in progress with no commits for a week |
| R13 | Gate counting errors (night, snow, two cars close together) | High (3) | Medium (2) | 6 | Detector + tracker tuned on local video; reconciliation every 10 s; measure NFR-03 | Bigali Nugmash | Counting accuracy below 95% on validation video |
| R14 | Guaranteed drivers do not find a space (guarantee violations) | Medium (2) | High (3) | 6 | Counter includes cars in transit; reconciliation; violation button and operator alert; review each violation | Both | More than 1% of guaranteed entries reported in the first pilot week |
| R15 | Merchant agreement for real payments is delayed | Medium (2) | High (3) | 6 | Start the agreement with the partner early; develop on the sandbox; pilot payment starts when the agreement is signed | Ansar Keles | No signed agreement by M2 |
| R16 | 2GIS API keys or terms block the map or route | Low (1) | Medium (2) | 2 | Request keys early; schematic and path inside the parking work without the map | Bigali Nugmash | No API key by week 3 |
| R17 | Two drivers are suggested the same free space | Medium (2) | Low (1) | 2 | Re-routing on every change; the count guarantee still holds; measure re-routes per trip | Both | More than 1 re-route per trip on average |

**Highest priority risks:** R3 (snow and night accuracy), R1 (access agreement), R2 (camera mounting), R14 (guarantee violations), R15 (merchant agreement). These are reviewed at each supervisor checkpoint.

## 9. Risk Review
- Risks are reviewed every two weeks in the team meeting and recorded in YouTrack.
- A risk is closed when its trigger no longer applies or its mitigation is complete.
- New risks are added as soon as they are identified, with the same fields.

## 10. Communication
- Team meeting: once per week, 30 minutes, with a status update on each task.
- Supervisor meeting: every two weeks, plus the checkpoints listed in Section 7.
- Partner contact: as agreed in the access agreement; all decisions about site changes are recorded in YouTrack.
- Communication channel: [state the channel you use].

## 11. Assumptions
- The pilot site and its camera are available for the full evaluation period.
- The team has the same weekly availability throughout the project.
- Pre-defense dates after M1 are set by the department and will be confirmed.