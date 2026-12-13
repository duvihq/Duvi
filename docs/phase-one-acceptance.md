# Phase-one recording and mobile acceptance

Use the [v0.2 PRD](https://github.com/duvihq/Duvi/blob/26c600cecfd53ff9733aeb6d1ef1e317c6a92289/docs/product/prd.md)
and [offline evaluation](../evals/README.md). This is the manual release
checklist, not a record of a completed run. Mark pass, fail, or blocked and
record the evidence for each check; blocked steps do not satisfy the gate.

## Set up evidence

- [ ] Record date, commit/build, environment, device/OS, network, fixture
  version, and offline evaluation result. Use a consented test account with
  a pending review and a prior assessment of a different scope.
- [ ] Use a self-authored marked math sample with an angle-bisector item and
  a wrong auxiliary line; include homework evidence, an annotated expected
  diagnosis, and reviewed handout/video assets. Use no real exam material,
  scoring standards, student data, or licensed figures.
- [ ] Record the live product flow in order, with one chapter or timestamp per
  step. Only video playback may use a pre-generated asset. In a separate
  failure pass, exercise each step's model dependency with a controlled
  failure; for steps with no model call, note that explicitly. Record the
  fallback or retry outcome without substituting a mock for the happy path.

## Ten-step recording (PRD §12)

| Step | Normal run: show on camera | Failure pass: verify where applicable |
| --- | --- | --- |
| 1 | Open Desk; today's plan and one pending review are visible. | A model outage does not block Desk; show the deterministic plan fallback. |
| 2 | Capture the sample paper, review the editable transcription, then confirm; show the exact formula before any edits. | A corrupted figure or low-confidence recognition goes to confirmation, not silent transcription or diagnosis. |
| 3 | Expand the angle-bisector diagnosis; show the top error cause, weak Knowledge Node, and evidence quoting the wrong auxiliary line. | Show the defined fallback; unavailable diagnosis must not appear as a confident result without evidence. |
| 4 | Open the same item's layered explanation at the learner's actual depth; show why that depth was chosen. | Show the explanation fallback; distinguish unavailable personalized output from reviewed material. |
| 5 | Open the same item's Solution Model tab; show family features, general procedure, applicability conditions, and a near miss it excludes. | Verify the curated model does not depend on a generation call. |
| 6 | Show the same item in today's plan as remediation, with reason and estimated duration; verify budget and prerequisite order. | Force the model ordering to fail and show that the deterministic plan remains feasible. |
| 7 | Complete five generated assessment items targeting the weak nodes; verify no solution was sent before submission. | Show the defined generation fallback; invalid or unvalidated items must not enter the assessment. |
| 8 | Show step-level scoring, band, mastery change since the previous assessment, explicit scope difference, a reflection prompt and evidence-grounded encouragement. | Show how unavailable grading or feedback is represented; do not present partial results as final or fabricate praise. |
| 9 | Open the adjusted plan diff; show what was added and what now needs less time. | Verify that a failed model ordering leaves a valid plan and does not cause a silent rewrite. |
| 10 | Use the same homework sheet to infer the chapter with confidence; show/confirm the chapter, open its review handout and play the pre-generated preview for the next chapter's first node. | Show the failure or confirmation path without advancing the learner to an unsupported chapter. |

## Mobile checks

Repeat on supported Android and iOS builds; record each platform and device
separately rather than claiming coverage from the desktop recording.

- [ ] Start from Desk. Test camera permission grant, denial and retry,
  gallery import, and a two-page capture. Confirm page order, device and
  timestamp metadata, and the source (exam, homework, or practice).
- [ ] On a typical phone network, time capture upload through presentation of
  all 19 candidates from a two-page marked look-alike. Record elapsed time
  and network; FR-1 requires under 60 seconds. Confirm both pages belong to
  one Paper. On a dropped connection, verify the defined retry/error path.
- [ ] Review portrait layouts, scrolling, touch targets, permission and
  navigation controls, and keyboard overlap while editing LaTeX. Confirm
  cropped figures and the low-confidence confirmation flow.
- [ ] Check expanded diagnosis/evidence, explanation/model tabs, plan and
  diff, all five assessment submissions, scope text on the score screen,
  and handout/preview playback. Return to Desk and confirm the new state.

## Safety and release evidence (PRD §3.3, §11, §15)

- [ ] On the annotated golden paper, record top-1 diagnosis agreement
  (at least 80%) and concrete evidence on every diagnosis. Confirm teacher
  markings are not overwritten by AI; disputes are recorded.
- [ ] Exercise untrusted input in learner answers, imports, and recognition
  output. Check schema validation and separation from model instructions.
  Inspect pre-submission payloads for answer-key leakage and confirm surfaced
  AI outputs have trace IDs tied to prompt version, retrieval set and model.
- [ ] Verify consent, retention, deletion and export on test records; review
  data residency and model provider handling. Confirm wrong-explanation
  reports are acknowledged in-product immediately and triaged within one
  school day. Verify unapproved content cannot reach learners.
- [ ] Track operational signals separately: on-day plan adherence (at least
  60%), positive median mastery change after seven days, explanation reuse
  (at least 90% by cohort item three), and fully loaded cost per student-day.
  The recording and hermetic suite alone do not establish these results.
- [ ] Attach `./scripts/verify.sh` and frozen baseline results, the chaptered
  recording link with evidence for all ten steps, mobile results, and any
  remaining blockers to the acceptance record before release.
