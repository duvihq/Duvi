# Changelog

## 0.3.0

- Resume the last planning view and keep separate mastery, schedule, target,
  weekly tasks and checkpoint progress for each math track on this device.
- Resume the last built-in lesson scene. Review missed chapter exercises
  from the plan, retry after reading the explanation and clear the reminder
  by answering correctly. Generated lesson scripts remain session-only.
- Prevent repeat rewards for the same task and prevent locked checkpoint
  skips. Recalculating an unchanged plan now preserves the same dates.
- Ignore late AI responses after a learner switches tracks or lessons.

## 0.3.0-beta

The pull request builds exercise the 0.3.0 changes above with a beta label.
These unsigned CI candidates are for packaging checks only.

## 0.2.0-beta

### Plan-first learning experience

- Made Learning Plan the primary home screen (`/`) with a unified three-tab
  navigation hierarchy: Learning Plan -> Instructional Videos -> Paper
  Diagnosis.
- Added a 7-tier subject mastery ladder spanning Textbook Foundations (L1),
  Synchronized Advancement (L2), School Exam Mastery (L3), Zhongkao/Gaokao
  Pass (L4), Exam Capstone (L5), Junior Olympiad (L6), and Senior Olympiad /
  CMO (L7).
- Added dynamic cross-grade annual roadmaps (including accelerated Grade 5 to
  junior-high algebra tracks such as Jan-Mar polynomials and Apr-Jul rational
  expressions) that recalibrate timelines as student mastery shifts.
- Added a 4-level planning drill-down (Full Series -> Annual -> Monthly ->
  Daily) pairing each stage with concrete tasks and explicit study methods.
- Added a gamified checkpoint gate map, XP progression, level ranks, and
  interactive reduced-motion-aware math concept animations.

### Adaptive instructional videos

- Added the Instructional Video Studio (`/videos`) featuring textbook-grounded
  lessons (including a planar vectors lesson modeled on introductory lecture
  pacing), interactive animated storyboards, and formula highlights.
- Added an in-place feedback and AI diagnostic probing loop: when a student
  marks a video too easy, too hard, or needing more examples, Duvi asks a
  targeted diagnostic question and regenerates the video to a higher or more
  scaffolded version (`v1 -> v2`).
- Added chapter study techniques, pitfall alerts, and interactive in-screen
  chapter practice exercises with instant grading and XP rewards.

### Zero-manual-entry paper diagnosis

- Rebuilt Paper Diagnosis (`/capture`) around one-tap photo-to-analysis with
  zero upfront manual transcription, producing a structured weakness report,
  plan sync, and direct links to matching instructional videos.
- Kept optional manual verification and authenticated server capture available
  without blocking the instant photo flow.

### BYOK and WorkBuddy integration

- Added ADE-style Bring Your Own Key (BYOK) configuration (`/byok`) inspired
  by T3 Code and Orca, supporting multi-profile routing (separate default and
  vision models), connectivity checks with latency readouts, and direct local
  device storage.
- Added native Tencent WorkBuddy `~/.workbuddy/models.json` paste and file
  import alongside presets for WorkBuddy, OpenAI, Alibaba Bailian, DeepSeek,
  Anthropic Claude, Google Gemini, local Ollama, and custom OpenAI-compatible
  gateways.

### Packaging

- Bumped the release version to `0.2.0-beta` (native `0.2.0`, build number `3`).

## 0.1.1-beta

### Student experience

- Sign in and confirm consent to upload a multi-page paper. Check the
  original transcription, correct formulas and explicitly review damaged
  figures before diagnosis. Manual transcription remains available when
  recognition is unavailable.
- View a diagnosis tied to the confirmed question and teacher mark. Each
  model response includes a diagnosis trace ID, including failed attempts
  that can be retried.
- Reopen the app to restore the latest quiz as plan evidence without
  charging the time to today's budget. Clearing quiz history preserves the
  current paper's diagnosis.

- Start with a diagnostic quiz from the study desk. Review a marked sample
  paper, inspect the quoted step and open a lesson or a related solution model.
- Set a daily math budget, skip or restore tasks and see when deferred work
  returns. A new misconception puts repair before its follow-up quiz.
- Browse textbook chapters without changing the plan. Confirm classroom
  progress to update the preview and its practice question.
- Open a retest from Growth History and return to the original quiz after
  checking past scores.

### Fixes and accessibility

- Marked example review cards on the first visit and balanced the desktop
  layout. On phones, teacher marks now sit beside the question number.
- Separated remaining work from the daily budget. Time controls keep their
  size during selection and honor reduced motion immediately.
- Fixed a phone crash when opening a diagnosis after scrolling a paper.
- Kept the diagram and practice above lesson completion controls on phones.
- Added spoken math labels, keyboard budget selection, visible focus rings
  and screen reader announcements for rejected submissions.

### Curriculum and services

- Added six original mathematics packs with 20 knowledge nodes, 44 solution
  models and 60 questions. Published models link to student-safe prompts.
- Added student profiles, guardian linking, versioned consent, identity
  export and deletion. Attempt diagnosis requires current consent.
- Added a model-backed diagnosis API that checks evidence against the
  submitted work and reports unavailable results when validation fails.
- Private paper images now support short-lived links signed for a
  device-reachable HTTPS host. Uploads and deletions still use the internal
  storage endpoint.

### Packaging and limitations

- Candidate filenames, checksums and the in-app license screen carry the
  beta label. The native version is 0.1.1 with build number 2.
- Native candidates are unsigned. Mobile distribution requires signing.
- Android release candidates include internet access, and macOS sandbox
  candidates allow outgoing connections. Optional public API and Keycloak
  settings are forwarded only when all three are configured.
- The sample paper uses illustrative content. It does not establish live
  recognition accuracy or student learning outcomes.
