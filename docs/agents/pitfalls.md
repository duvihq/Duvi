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

- **Symptom:** `pyright` strict reports dozens of `reportUnknown*` errors on
  `payload.get(...)` after validating an untyped JSON payload with
  `isinstance(payload, dict)`.
  - **Root cause:** `isinstance` narrows `object` to `dict[Unknown, Unknown]`,
    so every access stays unknown under strict mode.
  - **Guard / Check:** Narrow once through small helpers that `cast` to
    `dict[str, object]` / `list[object]` after the `isinstance` check. Enforced
    by `uv run pyright` in `./scripts/verify.sh`.

## AI, Retrieval & Evaluation

- **Symptom:** A model call that exhausts its retries or fails schema
  validation is recorded with `degraded=False` in the trace sink.
  - **Root cause:** `ModelGateway.invoke_structured` records the raw failed
    trace; only `invoke_structured_with_fallback` rewrites it with
    `degraded=True` and the failure kind.
  - **Guard / Check:** Use `invoke_structured_with_fallback` for any feature
    that has a deterministic fallback, and assert the recorded trace in its
    unit test.

- **Symptom:** A test expecting a schema-validation failure instead sees a
  provider error.
  - **Root cause:** `FakeModelProvider(responses=[...])` is consumed one item
    per attempt; gateway retries run out of scripted responses.
  - **Guard / Check:** Use `FakeModelProvider(default_response=...)` when every
    retry must return the same invalid payload.

## Tooling, Git & CI

- **Symptom:** With Flutter 3.50.3 and JDK 17, Android release builds fail
  in `:image_picker_android:lintVitalAnalyzeRelease` when lint calls
  `List.removeLast()`.
  - **Root cause:** Java 17 does not provide `List.removeLast()`; the method
    was introduced in Java 21.
  - **Guard / Check:** Run Android release builds with JDK 21. The release
    workflow uses Temurin 21. Locally, verify the selected JDK with
    `flutter doctor -v` and select JDK 21 with `flutter config --jdk-dir`
    if necessary.
