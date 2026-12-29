# PRD: Duvi AI 1:1 Learning Assistant (v1)

| Field | Value |
| --- | --- |
| Status | Draft for review |
| Version | 0.2 |
| Date | 2026-12-13 |
| Owner | Product |
| Reviewers | Curriculum team, Engineering |
| Supersedes | Informal requirements sketch v0.1 |
| Related | [GLOSSARY.md](../../GLOSSARY.md), [architecture.md](../architecture.md), [engineering.md](../engineering.md), [evals/README.md](../../evals/README.md) |

## 0. Change log

| Version | Date | Change |
| --- | --- | --- |
| 0.1 | - | Informal capability sketch (photo diagnosis, layered explanation, plans, sync, encouragement). |
| 0.2 | 2026-12-13 | Scope locked to Gaokao math; grading bands defined; content/data architecture separated from the public code repo; planning engine shape defined; review console added; non-goals and open decisions recorded. |

---

## 1. Summary

Duvi is an AI one-on-one learning assistant for Chinese high school students.
A student photographs a marked exam paper; Duvi diagnoses each question, groups
wrong answers into solution models, explains at a depth matched to what the
student actually knows, schedules what to study each day, re-tests
periodically, and keeps pace with school teaching.

V1 ships one real subject: **senior high mathematics, textbook edition PEP A
(Renjiao A), Gaokao national paper I (150 points, 120 minutes)**. Everything
else is either a read-only placeholder or explicitly out of scope.

## 2. Background and problem

A Chinese high-school student already has abundant content: textbook, teacher,
workbooks, question banks, recorded courses. What they lack is **judgment**:
which of today's 40 wrong answers actually matters, why the error happened,
whether the prerequisite is missing, and what to do in the next 20 minutes.

Private one-on-one tutoring addresses this but costs roughly 300-800 RMB per
session and depends on the individual tutor's diagnosis skill. Duvi's bet is
that the diagnosis loop - not content volume - is the defensible product.

Two failure modes already observed in comparable AI education products are
explicitly designed against:

1. Routing every decision through an LLM, producing slow, non-reproducible,
   unverifiable behavior at student scale.
2. Treating "AI grading" as a black box that contradicts the teacher's own
   marking, destroying trust on the first disagreement.

The architecture already encodes the countermeasure: deterministic algorithms
for selection and objective grading, LLM judgment only where semantics are
required, always behind strict schemas. See
[ADR-0001](../adr/0001-hybrid-adaptive-retrieval-and-knowledge-hub.md).

## 3. Goals and non-goals

### 3.1 Goals

- **G1.** A student can photograph a marked paper and receive a per-question
  diagnosis with stated evidence within a usable latency.
- **G2.** Every wrong answer maps to a canonical Knowledge Node and an Error
  Tag, and feeds a solution-model view the student can generalize from.
- **G3.** Duvi produces a daily, executable study plan that respects a time
  budget and prerequisite order, and explains each choice.
- **G4.** Duvi generates level-appropriate assessments, grades them at step
  level against a rubric, and shows progress as Knowledge Node mastery change
  alongside a letter grade.
- **G5.** Duvi keeps review and preview aligned with the school's actual
  teaching progress using homework evidence, not a timetable integration.
- **G6.** Encouragement and reflection are grounded in concrete evidence from
  the student's own work, not generic praise.
- **G7.** Curriculum staff can review, correct, and publish every piece of
  AI-generated content and every policy parameter that affects learners.

### 3.2 Non-goals (v1)

- Non-math subjects beyond read-only placeholders.
- Timetabled school-system integration and multi-textbook-edition support.
- Per-student real-time video rendering, and digital-human avatars.
- Automated grading that overrides the teacher's marking.
- Parent-facing reporting beyond a plan-visibility and progress summary.
- Payments, subscriptions, and price validation.
- Full national Knowledge Node coverage; see 5.4.

### 3.3 Success metrics

| Metric | Definition | V1 target |
| --- | --- | --- |
| Diagnosis agreement | Share of questions whose top-1 error cause matches curriculum-team annotation | >= 80% on the golden paper |
| Diagnosis evidence rate | Share of diagnoses that cite a concrete step or knowledge node | 100% |
| Grading deviation | Mean absolute point deviation vs. teacher marking, free-response items | <= 2 points per item |
| Plan adherence | Share of planned tasks completed within the planned day | >= 60% |
| Mastery movement | Median Knowledge Node mastery delta after a 7-day cycle | > 0 |
| Content reuse | Share of served explanations generated once and reused | >= 90% by item 3 of a cohort |
| Cost per student-day | Model + rendering + storage, fully loaded | Tracked, capped per 9.2 |

A premium per-seat pricing model was discussed in earlier product rounds. It
remains an unvalidated hypothesis, is tracked outside this repository, and is
not a requirement of this document.

## 4. Users and roles

### 4.1 Personas

- **Student** (primary): senior high, preparing for Gaokao, uses a phone to
  photograph papers and study between classes.
- **Guardian**: buys the product, sets expectations about daily study time,
  wants visible evidence of progress.
- **Curriculum reviewer**: subject expert who owns node definitions, rubrics,
  error taxonomy, and approves generated content.
- **Content operator**: runs the review queue, imports papers, handles
  escalations.
- **Support**: answers "the AI is wrong" reports; needs a trace per answer.

### 4.2 Role-permission model

Every tunable product policy is a typed setting with an owning role set. This
is one mechanism, not four ad-hoc switches, so that new subjects and school
stages do not require structural change.

| Setting | Controls | Roles allowed to change | Default |
| --- | --- | --- | --- |
| `daily_study_time_budget` | Minutes available per day | Guardian only; Guardian + Student; Student (org-level choice) | Guardian + Student |
| `subject_score_weight` | Share of study time per subject, from Gaokao point weight | Curriculum | National Paper I weights |
| `task_conflict_priority` | Order of homework, remediation, preview when they compete | Student or Curriculum | Homework first |
| `incomplete_task_policy` | Rollover, compress, or drop an unfinished task | Curriculum only | Rollover once, then drop |
| `grading_band_table` | Band cutoffs | Curriculum | 8.2 |
| `praise_copy_spec` | Encouragement copy rules | Curriculum | 7.12 |

Guardian and Curriculum roles are never allowed to edit each other's settings.
Unfinished-task handling is deliberately not delegable to the student.

## 5. Scope

### 5.1 In scope for v1

| Capability | V1 behavior |
| --- | --- |
| Math learning plan | Executable daily plan for one subject |
| Paper diagnosis | Photo in, per-question error cause with evidence |
| Layered explanation | Node-level lesson plus student-level explanation text |
| Solution model view | Curated math solution models with applicability conditions |
| Assessment | LLM-generated, validated, stored items; step-level grading |
| Score history | Band plus mastery change, comparability caveats shown |
| Curriculum sync | PEP A chapter order; progress inferred from homework |
| Review console | Policy settings, review queue, override decisions |
| Encouragement | Evidence-grounded feedback and reflection prompts |

### 5.2 Placeholders

- Other five Gaokao subjects appear as cards with no data and no actions.
- Video lessons play from a pre-generated library; no live rendering.
- Preview videos exist only for nodes in the demo closure.

### 5.3 Out of scope

See 3.2. Additional technical non-goals: offline paper capture, handwriting
recognition beyond printed-plus-student-answer math, and multi-tenant
curriculum customization.

### 5.4 Content boundary

The demo closure is **the node set of the sample paper plus its transitive
prerequisites**, estimated at 40-60 Knowledge Nodes. It is not the textbook.

Estimates for planning only, not commitments:

| Scope | Nodes (est.) | Curriculum effort |
| --- | --- | --- |
| Demo closure | 40-60 | 1-2 person-weeks |
| PEP A senior high math, full | 300-450 | ~300 person-hours |

Content work per node: definition, prerequisites, 2-3 solution models, grading
rubric fragments, common error tags, one handout.

## 6. Terminology

New terms introduced by this PRD. They are not yet normative; promoting them
into [GLOSSARY.md](../../GLOSSARY.md) is a separate follow-up.

| Term | Definition |
| --- | --- |
| **Desk** | The student home surface: capture entry, today's tasks, pending reviews. |
| **Paper** | One photographed exam, homework sheet, or practice set with capture metadata and a marking status. |
| **Capture** | The image-plus-recognition record for one Paper, including the corrected LaTeX. |
| **Diagnosis** | The per-question analysis of an Attempt: error cause, weak nodes, evidence. |
| **Error Tag** | A controlled-vocabulary cause label (concept gap, model not acquired, computation, misreading, step omission, time pressure). |
| **Solution Model** | A named, reusable solution pattern under which several Knowledge Nodes co-occur, with applicability conditions and a general procedure (for example, angle-bisector model, hand-in-hand congruent-triangle model). Curated by humans, never generated per request. |
| **Study Plan** | A dated, ordered set of Study Tasks constrained by budget and prerequisites. |
| **Study Task** | One unit of planned work: remediation, homework follow-up, preview, or assessment, with estimated minutes and covered nodes. |
| **Generated Assessment** | A set of Questions produced or selected for one learner, with scope and difficulty metadata. |
| **Score Record** | Immutable graded result: raw score, max score, per-item step scores, rubric version. |
| **Grade Band** | Display-layer letter for a whole paper (`C`, `B`, `A`, `S`, `SS`, `SSS`), always derived, never stored. |
| **Handout** | A reviewed, reusable study document for one node or solution model. |
| **Curriculum Sync** | The mapping from the current teaching position to review and preview content. |
| **Review Item** | A draft generated artifact awaiting curriculum approval, with a lifecycle state. |

Note the deliberate split between **Course** (curated, reusable, reviewed
media) and **Explanation** (generated, student-specific text). Conflating them
was the main ambiguity in v0.1.

## 7. Functional requirements

Priority: P0 blocks the demo, P1 ships in v1, P2 next.

### FR-1 Desk entry and paper intake (P0)

- Desk is the single entry surface; capture is one tap from it.
- Upload accepts camera, gallery, and multi-page; a page may contain several questions.
- Each capture records device, timestamp, and page order.
- The student names or confirms the source (exam, homework, practice) because
  downstream plan generation depends on it.

*Acceptance:* a 2-page, 19-question marked paper uploads and produces one
Paper with 19 question candidates in under 60 seconds on a typical phone
network.

### FR-2 Formula recognition and confirmation (P0)

- Printed text, formulas, geometry figures, and **student handwriting** are
  recognized separately.
- Every question presents an editable LaTeX transcription before diagnosis runs.
- Figures are stored as cropped image assets referenced by `figure_asset_keys`.
- Confidence below threshold forces a confirmation step, never a silent guess.

*Acceptance:* the sample paper's wrong answer is transcribed correctly without
manual edit; a deliberately corrupted figure routes to confirmation instead of
producing a diagnosis.

### FR-3 Per-question diagnosis (P0)

- For each attempted question Duvi returns: correctness per the teacher's
  marking when present, Error Tags ranked with confidence, weak Knowledge
  Nodes, one Solution Model link, and **the evidence** for the judgment.
- Evidence must quote the specific step, line, or omission that triggered the tag.
- AI never marks a teacher-correct answer as wrong; where it disagrees, it
  files a disagreement record instead (see FR-12).
- The student can reject a diagnosis with a reason; rejections are logged and
  sampled by curriculum.

*Acceptance:* on the sample paper, the angle-bisector item yields the expected
tag, node, and solution model, with evidence quoting the incorrect auxiliary
line.

### FR-4 Layered explanation (P0)

- Depth is a function of node mastery, prerequisite closure, and error tags,
  not of grade level.
- Three depths: concept repair, model application, competition-grade method.
- Each explanation states which depth was chosen and why, in one sentence.
- Explanations are text plus diagram annotations; video is optional and
  pre-generated.

*Acceptance:* the same question produces materially different explanations for
a low-mastery and a high-mastery simulated profile.

### FR-5 Solution model view (P0)

- A Solution Model exposes: common features of the problem family, general
  procedure, applicability conditions, boundary cases, and 2-3 linked items.
- Models are human-curated content with version and reviewer, not per-request
  generation.
- Cross-subject model categories are a placeholder only.

*Acceptance:* the sample wrong answer links to a model whose applicability
conditions correctly exclude one near-miss item.

### FR-6 Study plan (P0)

- A plan covers one day by default; the week view is a projection of daily plans.
- Every Study Task carries covered nodes, type, estimated minutes, and a
  one-line reason.
- Plan generation follows the three-layer model in section 9.
- A new student with no history starts from a diagnostic assessment, not a plan.
- Plan changes caused by new evidence are shown as a diff, not a silent rewrite.

*Acceptance:* plan total minutes never exceeds the budget; no task violates a
prerequisite; a fake-LLM ordering produces a valid deterministic fallback plan.

### FR-7 Generated assessment (P1)

- Items are generated by LLM, then **validated before storage**: answer
  correctness, self-consistency, duplicate detection against the learner's
  history and the item pool, node mapping, difficulty estimate.
- Validated items enter a shared pool and are reused across learners.
- An external question bank must be pluggable behind the same source port.
- Assessment scope metadata is mandatory: node set, difficulty profile,
  item count, total points.

*Acceptance:* a deliberately wrong generated answer is rejected and never
served; the same item is not re-served to the same learner within the
deduplication window.

### FR-8 Step-level grading (P0)

- Free-response items are graded against a structured, versioned rubric whose
  criteria map to points, mirroring the official marking scheme.
- Objective and fill-in items are graded deterministically.
- Consequential credit is explicit: a wrong intermediate result does not
  automatically void a correct later method.
- Output is a Score Record with per-step scores plus a short justification per
  criterion.
- Bands are derived at display time only (section 8).

*Acceptance:* on the sample paper's free-response items, AI-vs-teacher deviation
is within 2 points on average and no item differs by more than 4 points without
a logged disagreement.

### FR-9 Score history and comparison (P1)

- History shows raw score, band, and per-node mastery change.
- Mastery change is the primary longitudinal signal; raw score is secondary.
- When max score, difficulty, or scope differ, the difference is displayed
  explicitly and the comparison never presents a bare number.
- Comparisons across differing scope are limited to the shared node subset.

*Acceptance:* two papers with different max scores and different node sets
produce a comparison that never claims a like-for-like improvement.

### FR-10 Curriculum sync (P1)

- Duvi infers the current teaching position from recent homework node coverage
  and shows the confidence and the evidence used.
- The student confirms or corrects the inferred chapter; confirmation raises
  confidence and is remembered.
- Review content is generated for the current chapter; preview content is
  generated for the next chapter in PEP A order.
- No timetable or school-system integration in v1.

*Acceptance:* given one homework sheet, Duvi names the chapter, and the preview
lesson covers exactly the next chapter's first node with its prerequisites.

### FR-11 Reflection and encouragement (P1)

- After grading, Duvi produces a reflection prompt that asks the student to
  state what went wrong last time, which method was used this time, and what to
  check first next time.
- Encouragement must cite a concrete, verifiable fact from the learner's own
  work; generic praise is prohibited by the copy spec.
- Copy rules include a taboo list for score-drop situations and a frequency cap.

*Acceptance:* every generated encouragement passes a schema check that requires
at least one evidence reference; a score drop never produces celebratory copy.

### FR-12 Curriculum console (P1)

- Policy settings with role-based edit permission (4.2).
- Review queue: draft, approve, reject with reason, publish, deprecate.
- Every published artifact records reviewer, timestamp, and version.
- Disagreement and rejection reports sampled per week with an SLA in section 11.
- Override decisions from the student are visible here.

*Acceptance:* an artifact cannot reach learners without a transition through
`approved`, enforced in storage, not in UI code.

### FR-13 Content pipeline and reuse (P0)

- Three reuse tiers, see 10.3.
- Any content keyed by learner identity must be cheap text, never rendered media.
- Content packages are versioned and imported through one importer across
  environments.

*Acceptance:* serving the same wrong answer to a second learner produces zero
new heavy generation calls; cache keys demonstrably exclude learner identity
for tier-1 and tier-2 content.

## 8. Grading model

### 8.1 Rubric first

The core grading asset is the **step-level rubric**, derived from the official
marking scheme. Grading is rubric application, not free-form judgment. Each
criterion carries: id, description, points, and the evidence required to award
it. Rubrics are versioned content, reviewed by curriculum.

### 8.2 Band table

Percent of max score, calibrated on the 150-point Gaokao Paper I.

| Band | Score rate | Points (of 150) |
| --- | --- | --- |
| SSS | >= 97% | 146-150 |
| SS | 92.5% - 97% | 139-145 |
| S | 87.5% - 92.5% | 132-138 |
| A | 80% - 87.5% | 120-131 |
| B | 60% - 80% | 90-119 |
| C | < 60% | 0-89 |

Rationale: A is anchored at the requested 80%. SSS is defined as a rate rather
than exact full marks because free-response items of 77 points make exact
scores rare, which would make the top band unreachable. B's floor sits at the
conventional pass line (60%) so guardians can read it without explanation.

### 8.3 Invariants

1. **Bands are display only.** Persist raw score, max score, and step scores.
   Bands are computed by a pure function of `(raw_score, max_score, band_table)`.
   Changing the table must re-render history without a data migration.
2. **Truncate, do not round.** Internal accumulation is exact; display truncates
   to an integer before banding, so a disputed half point never gifts a band.
3. **Bands attach to papers, not nodes.** Node-level progress is a percentage
   mastery, never a letter.
4. **Bands require scope metadata.** A band is comparable only within the same
   paper scope and difficulty profile.

## 9. Planning engine

### 9.1 Three layers

The plan is not purely deterministic (rigid) and not free-form LLM (unverifiable).

1. **Constraint layer (deterministic).** Enumerate feasible tasks for the day:
   within the time budget, prerequisites satisfied, spaced-repetition due, per-
   subject cap respected, not duplicated. Each task is a structured value with
   type, covered nodes, estimated minutes, and deadline.
2. **Arbitration layer (LLM).** Given the feasible set and the weights, choose a
   subset and order it. Output schema is a ranked list of task ids plus one
   reason sentence per choice. The model cannot invent tasks, alter durations,
   or change task attributes.
3. **Validation layer (deterministic).** Re-check the LLM selection against every
   constraint. On any violation, fall back to the deterministic ordering
   `priority = f(score_weight, mastery_gap, prerequisite_closure, spacing_due, deadline)`.

### 9.2 Bounds

Every planning call carries a timeout, a token cap, and a retry cap, with
structured cost logging. A model outage degrades to the deterministic plan; it
never blocks the Desk.

### 9.3 Why not pure determinism

A deterministic scheduler is testable but rigid: it cannot express "this student
is exhausted before tomorrow's exam, do the short remediation only". The
three-layer shape keeps the feasible set authoritative while letting judgment
operate only inside it. Swapping in a fake arbiter keeps all tests green, and
arbitration quality is measured in the evaluation suite rather than asserted.

## 10. Content architecture and data governance

### 10.1 Three distinct stores

| Data | Home | Note |
| --- | --- | --- |
| Question bank, rubrics, nodes, plans, scores | PostgreSQL relational tables | Single operational database |
| Concept cards, semantic retrieval | Same database, vector column | Decided in ADR-0001 |
| Images, PDFs, handouts, video | Object storage behind `asset_key` + version | MinIO locally, private cloud bucket in production |

No new datastore selection is required; the decision already exists. What is
required is content governance.

### 10.2 Content lifecycle

Every learner-visible artifact carries `status`, `version`, `reviewer_id`,
`published_at`. Allowed transitions are enforced in storage:

`draft -> in_review -> approved -> published -> deprecated`

`rejected` returns to `draft` with a reason. No path reaches `published`
without `approved`.

### 10.3 Reuse tiers

| Tier | Content | Key | Reuse | Review |
| --- | --- | --- | --- | --- |
| 1 | Node lessons, handouts, videos | node id + version | All learners | Required before publish |
| 2 | Generated questions and worked solutions | content hash + validation record | All learners | Sampled, plus reported items |
| 3 | Explanations, feedback, encouragement | learner id + error context | Single learner, short TTL | Copy spec enforced by schema |

Rationale: a learner-specific key on heavy content makes reuse approach zero,
so the cost model collapses. Tier 3 is cheap text only.

### 10.4 Repository boundary

The code repository must stay free of licensed or student content.

- Question text in Chinese cannot be committed: the repository policy test
  rejects CJK characters in any Markdown file, and the repository is public.
- The repository holds schemas, the importer, validators, and self-authored
  sanitized seed fixtures only.
- Licensed papers, marking schemes, original figures, and student submissions
  live in the database and private object storage.
- Working copies for import live under `.local/`, which is already ignored.

### 10.5 Chinese content specifics

1. **Formula storage.** LaTeX source only; rendering happens client-side.
2. **Figures.** Geometry items cannot be expressed in LaTeX. `Question` must
   carry figure asset references from the start.
3. **Keyword search.** Vector search alone is insufficient for exact term
   matching in Chinese. Start with trigram similarity; adopt a Chinese
   tokenizer extension only when item volume justifies it.
4. **Embeddings.** The embedding model must be evaluated on Chinese retrieval
   quality with its own golden set, not assumed to transfer.
5. **Wiki migration.** Concept cards currently live as English Markdown in the
   repository. Chinese cards force versioned in-database content. Migrating now,
   while one card exists, is cheaper than migrating later.

## 11. Compliance, safety and operations

- Students are minors, and their paper images contain personal data. Age-based
  guardian consent, retention limits, deletion, and export are in scope for v1,
  not deferred to general availability.
- Data residency: learner data and content assets stay in-country; model
  providers must have a documented data-handling posture, and cross-border
  transfer requires explicit review.
- Prompt injection: every piece of learner input, imported item, and OCR output
  is untrusted data, kept out of the instruction channel and schema-validated.
- Answer-key leakage: generated assessment items must never include the solution
  in the payload sent to the client before submission.
- Correction SLA: a learner-reported wrong explanation is acknowledged in-product
  immediately and triaged by support within one school day.
- Every AI output surfaced to a learner carries a trace id so support can
  reconstruct the exact prompt version, retrieval set, and model.

## 12. Demo script (acceptance scenario)

The demo is a real product flow, not a clickable mock.

1. Open Desk. Today's plan and one pending review are visible.
2. Capture the sample math paper, review the transcription, confirm.
3. Diagnosis list: the angle-bisector item is expanded - error cause, weak node,
   evidence quoting the wrong auxiliary line.
4. Layered explanation for that item at the student's actual depth, stating why
   that depth was chosen.
5. Solution model tab for the same item: family features, general procedure,
   applicability conditions.
6. Show the same item entering today's plan as a remediation task with a reason
   and an estimated duration.
7. Complete a generated assessment of five items targeting the weak nodes.
8. Score screen: step-level scoring, band, mastery change since the previous
   assessment, explicit scope difference, one reflection prompt and one
   evidence-grounded encouragement.
9. Adjusted plan diff: what was added, what now needs less time.
10. Same homework sheet drives curriculum sync: chapter identified with
    confidence, review handout for the current chapter, preview video for the
    next chapter's first node.

All steps run live except video playback, which is a pre-generated asset. Every
step has a defined degradation path when a model call fails.

## 13. Risks

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Formula and handwriting recognition quality | Errors cascade through everything downstream | Editable transcription with mandatory confirmation; purchase specialized OCR; measure per-page accuracy |
| Generated item validity | A wrong answer key destroys trust irreversibly | Multi-check validation before storage; never serve unvalidated items; sampled human audit |
| LLM plan overruns constraints | Student gets an impossible day | Deterministic feasible set plus post-validation fallback (9.1) |
| Review throughput | AI generation outpaces curriculum capacity | Reuse tiers 1 and 2; sampling for tier 2; hard rule against unreviewed heavy content |
| Band inflation and disputes | Parental distrust, support load | Truncation, deviation logging, bands never stored, disagreement report |
| Textbook and exam paper copyright | Legal exposure | Licensed content stays in the database; no licensed text in the public repo |
| Public repository exposure | Product design visible to competitors | Accept for code; keep content and pricing out of the repository |
| Minors' data handling | Regulatory and reputational | Compliance in scope for v1 (section 11) |
| Digital human scope creep | Cost and schedule blowup | Explicit non-goal; distillation research tracked separately |

## 14. Open decisions

| Id | Decision | Owner | Blocking |
| --- | --- | --- | --- |
| OD-1 | Sample paper and official marking scheme handover | Product | Demo content closure |
| OD-2 | Confirm demo node closure list and solution model inventory | Curriculum | FR-3, FR-5 |
| OD-3 | Knowledge asset schema for solution models and error tags | Engineering + Curriculum | FR-3, FR-5 |
| OD-4 | Chinese tokenizer: trigram first, tokenizer extension later | Engineering | FR-2 search quality |
| OD-5 | Embedding model selection with a Chinese retrieval golden set | Engineering | RAG quality |
| OD-6 | Timing of wiki migration from repository files to database | Engineering | 10.5 |
| OD-7 | Video production route and its review gate | Curriculum | FR-4, FR-10 |
| OD-8 | Digital human: distillation approach, technical study, licensing | Engineering | Not blocking v1 |
| OD-9 | Guardian reporting surface scope | Product | P2 |

## 15. Milestones

| Milestone | Contents | Exit criteria |
| --- | --- | --- |
| M0 | Content schema, sample question structured end to end, importer | One real question with rubric, figures, nodes, error tags loads from a content package |
| M1 | Capture, recognition, diagnosis | Golden paper diagnoses with evidence (FR-2, FR-3) |
| M2 | Plan and assessment | Plan respects budget and prerequisites; assessment grades at step level (FR-6, FR-7, FR-8) |
| M3 | Curriculum sync and reflection | Chapter inference confirmed; reflection copy passes spec (FR-10, FR-11) |
| M4 | Review console and demo hardening | Unreviewed content cannot reach learners; demo script runs end to end |

Release gate: `./scripts/verify.sh` passes, the golden evaluation set reports no
regression against baseline, and every item in section 12 has a recorded run.
