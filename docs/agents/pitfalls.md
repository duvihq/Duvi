# Pitfalls

Real mistakes, subtle bugs, and framework or tooling traps this project has
already encountered—recorded once so neither humans nor coding agents repeat
them.

## How to maintain this file

- **Record only real traps.** Do not pre-fill this file with generic best
  practices or hypothetical warnings.
- **Keep every entry factual and concise:**
  - *Symptom*: what broke or misled us.
  - *Root cause*: why it happened.
  - *Guard / Check*: the concrete rule, workaround, or automated lint/test
    that prevents recurrence.
- **Promote to code whenever possible.** A rule that lives only in prose gets
  forgotten. If a pitfall can be enforced by a linter, static check, or test,
  add the check and cite its file path here.
- **Never store secrets or private operational details** (credentials,
  accounts, hostnames, keys) in this file.

## Architecture & State Machines

*(No entries yet.)*

## Flutter / Dart Client

- **Symptom:** With a 15-minute budget, a review used 10 minutes and the
  forecast put the retest tomorrow. A fresh day could repeat the review
  forever, even with the same budget and chapter.
  - **Root cause:** Discarding all completions at midnight lost which
    prerequisites and tasks had already been covered in the current round.
  - **Guard / Check:** Track prior coverage separately from today's work,
    reset daily minutes and skips, and compare actual calendar advances
    against the forecast in `apps/client/test/study_resume_test.dart`.

- **Symptom:** A 16/20 quiz with 4/8 on angle bisectors could skip repair
  until restart. A 12/20 quiz with 8/8 on that node could add it instead.
  - **Root cause:** The completion callback sent only totals. Recall read
    the repair node, while both task durations used the overall score.
    Testing for default field values also allowed a late startup read
    after the student opened and cleared a paper.
  - **Guard / Check:** Derive both decisions from the same score record,
    shorten work only with evidence for that node, and restore only into
    the untouched startup snapshot. See `apps/client/test/plan_mastery_test.dart`
    and `apps/client/test/saved_quiz_plan_test.dart`.

- **Symptom:** Reopening Duvi showed new-student onboarding and an empty
  forecast even though Growth History still listed a completed quiz.
  - **Root cause:** `StudyDay` is session memory. Scores persist behind
    `QuizHistoryStore`, and the plan never read them. Replaying `grade`
    would also charge today's budget and could replace work started while
    the read was still in flight.
  - **Guard / Check:** Startup recall restores the newest quiz as plan
    evidence and repair-node mastery without spent time, ignores a late
    read after the session changes or history is cleared, and drops that
    evidence on clear. See `apps/client/test/saved_quiz_plan_test.dart`.

- **Symptom:** Removing the web exclusion dirties the checkout after dependency
  installation.
  - **Root cause:** Flutter 3.50.3 automatically adds platform directories
    to the analyzer exclusions during `flutter pub get`.
  - **Guard / Check:** Keep Dart under `lib/`. The web runner policy test in
    `services/api/tests/policy/test_repo_rules.py` rejects Dart in `web/`
    and checks that the release manifest resolves its icon assets.

- **Symptom:** Reflection text was still in hidden browser inputs after
  leaving the quiz, despite not being in the score store.
  - **Root cause:** Flutter Web's default empty autofill hints still let the
    browser create a form that outlives the field.
  - **Guard / Check:** Use `autofillHints: null` for in-memory learner drafts.
    See `apps/client/test/features/quiz/quiz_screen_test.dart` and
    `apps/client/test/desk_test.dart`.

- **Symptom:** An expansion row inside a colored panel lost ink feedback.
  - **Root cause:** The decoration covered the nearest Material surface.
  - **Guard / Check:** Give the panel a transparent Material child; the
    sample flow in `apps/client/test/desk_test.dart` exercises both rows.

- **Symptom:** `flutter analyze --fatal-infos` failed in CI (Flutter 3.50.3)
  with `deprecated_member_use` on `package:flutter/material.dart` and
  `RadioListTile`'s `groupValue` / `onChanged` parameters.
  - **Root cause:** Flutter 3.47+ moved Material widgets to the standalone
    `material_ui` package (`package:material_ui/material_ui.dart`), and
    Flutter 3.32+ deprecated per-tile radio state in favor of an ancestor
    `RadioGroup<T>`.
  - **Guard / Check:** Depend on `material_ui` in `apps/client/pubspec.yaml`,
    import `package:material_ui/material_ui.dart`, and wrap radio options in
    `RadioGroup<T>`. Enforced by `Flutter Client Checks` in
    `.github/workflows/ci.yml` (`flutter analyze --fatal-infos --fatal-warnings`).

## Backend, Database & Storage

- The review queue still parsed each package when SQLite 3.46.1 reported
  an index scan. The plain `json_extract` expression left a function call
  inside the read loop. Keep the guarded title expression identical in the
  query and index. `services/api/tests/integration/test_review_queue.py`
  checks the actual read instructions with and without the index.

- **Symptom:** A phone or browser cannot load a paper `read_url`, or MinIO
  returns `SignatureDoesNotMatch` after the URL host was changed to the public
  name.
  - **Root cause:** SigV4 covers the host. Signing `STORAGE_ENDPOINT` and
    rewriting the URL invalidates the signature. `localhost` is not reachable
    from a phone. Local Compose MinIO is HTTP (`STORAGE_SECURE=false`) while
    the public endpoint stays HTTPS. A reverse proxy that replaces `Host`
    invalidates the signature. Missing CORS rules can block browser reads.
  - **Guard / Check:** `MinioAssets` signs an optional validated public HTTPS
    endpoint with a dedicated client and configured region. Writes stay on the
    internal client. See `services/api/tests/unit/test_paper_storage.py` and
    [docs/api-persistence.md](../api-persistence.md).

## AI, Retrieval & Evaluation

*(No entries yet.)*

## Tooling, Git & CI

- **Symptom:** The generated mobile stage resolved `vector_math` 2.4.3
  while the checked-in Flutter lockfile specified 2.4.4.
  - **Root cause:** Runner generation left the staged build free to
    resolve a different dependency graph.
  - **Guard / Check:** Restore the source lockfile after runner generation,
    run `flutter pub get --enforce-lockfile` and build with `--no-pub`.

- **Symptom:** Unsigned Android and macOS release candidates cannot reach
  the API or Keycloak even when the public client settings are present.
  - **Root cause:** Flutter 3.50.3 grants `android.permission.INTERNET` only
    in the debug and profile manifests. Its macOS sandbox entitlements do
    not include `com.apple.security.network.client`.
  - **Guard / Check:** `scripts/build_release.py` adds that permission to
    the staged release manifest exactly once and sets outgoing network on
    both sandbox entitlements. See
    `services/api/tests/unit/test_build_release.py`.

- **Symptom:** With Flutter 3.50.3 and JDK 17, Android release builds fail
  in `:image_picker_android:lintVitalAnalyzeRelease` when lint calls
  `List.removeLast()`.
  - **Root cause:** Java 17 does not provide `List.removeLast()`; the method
    was introduced in Java 21.
  - **Guard / Check:** Run Android release builds with JDK 21. The release
    workflow uses Temurin 21. Locally, verify the selected JDK with
    `flutter doctor -v` and select JDK 21 with `flutter config --jdk-dir`
    if necessary.
