# 0003. Study Desk preview and product decision log

**Status:** Accepted for 0.1.0 preview only
**Date:** 2026-12-13

## Context

The [PRD v0.2](https://github.com/duvihq/Duvi/blob/26c600cecfd53ff9733aeb6d1ef1e317c6a92289/docs/product/prd.md)
describes a live ten-step scenario for PEP A mathematics, not a slide deck.
The repository contains an adaptive assessment skeleton, not a licensed
paper, an approved model endpoint or a reviewed video library.

## Decision

| Area | Choice and rationale | Release condition |
| --- | --- | --- |
| Desk and plan (FR-6) | Start with a returning **example** learner so the pending review and plan are discoverable. Keep the new learner diagnostic separate. Default to 45 minutes for math; show durations, evidence and the impact of changes. Reject infeasible rankings instead of blocking on a model. | Calibrate priority, spacing and budget policy with Curriculum. |
| Intake (FR-1/2, OD-1) | Use an original two-page set for a reproducible path. Keep camera and gallery images local. Never substitute a canned transcription for a personal photo: require manual input without approved OCR. | Obtain consent, licensed paper and marking scheme, validate handwriting, figures and latency with an in-country provider. |
| Diagnosis (FR-3/4/5, OD-2/3) | Start with a counterexample to the midpoint construction: unequal sides, internal bisector, vector normalization. Respect teacher marks, quote the submitted step and separate unsupported judgments from observed errors. | Curriculum must review the node closure, linked models, thresholds and near misses. |
| Assessment (FR-7/8/9/11) | Use deterministic exercises when model generation is unavailable. Compute bands on display after truncation. Compare shared nodes, not unlike totals. Save only anonymous numeric history locally, not answer or reflection text. | Production grading stays server-side; validate model output and teacher deviations on a golden set before serving. |
| School sync (FR-10, OD-7) | Infer only from homework, ask for correction and keep preview adjacent in PEP A order. Prefer a clearly labelled fallback over an invented school position or unreviewed video. | Publish versioned reviewed assets through the content gate. |
| Review (FR-12/13) | Separate curriculum controls from the learner client. No learner identity in heavy cache keys. No public upload of learner data. | Enforce identity, review and retention in production storage. |
| Search and roadmap (OD-4/5/6/8/9) | Trigram before tokenizer; benchmark embeddings on Chinese queries before adoption. Migrate cards before private imports. Defer avatars and guardian reporting beyond plan visibility. | No production provider or additional role assumed. |

## Consequences

**2026-12-13, time-constrained learners.** Only explicit confirmation
changes the school task. Use the next compulsory chapter, or review the
last one at the end. A fresh misconception reopens the full repair and
its retest, ahead of unrelated review and preview. Count completed plan
minutes against the budget. Skipping is reversible and is not completion.
Project each known task once, assuming completion on the first feasible
day, rather than inventing new work. This session-only projection is not
durable cross-day scheduling.

**2026-12-13, saved quiz recall.** Reopening the app restores the newest
saved quiz as plan evidence and repair-node mastery. It does not replay
completion, charge that quiz against today's budget, or recreate a cleared
paper. A result that arrives after the learner has already changed today's
plan is ignored. Clearing history drops the restored evidence. With no
saved quiz, the forecast stays empty.

**2026-12-13, content handoff.** The supplied Shandong Paper I handout has
19 questions (150 points) and estimated classroom checkpoints, not student
marks or the bisector example. Import it privately for self-assessment; do
not hard-code its text, conflate an estimate with official marking, or
manufacture a student submission. Use Simplified Chinese for both student
and curriculum interfaces, and English for code and documentation.

Keep Flutter, Riverpod, go_router and the current API boundaries. The preview
must run without credentials; deterministic feedback is not model output.
Local device state is not an authoritative learner record. It is inappropriate
for real student deployment until consent, deletion/export, residency, review
and monitoring are operational. A candidate build is not release clearance:
require verification, golden evaluation against a baseline, and a recorded
run of every acceptance step before publishing.
