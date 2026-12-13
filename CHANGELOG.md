# Changelog

## 0.1.1-beta (unreleased)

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
