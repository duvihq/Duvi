# Engineering Standards

Detailed engineering standards for **Duvi**, synthesizing Google engineering
practices, Effective Dart guidelines, and production AI-system discipline.
[AGENTS.md](../AGENTS.md) holds the concise day-to-day rules; read this
document when designing interfaces, state machines, services, AI pipelines,
or tests.

---

For Flutter presentation changes, follow the [UI and interaction guidelines](../design/ui-ux.md)
and [motion guidelines](../design/motion.md). Include their review cases in the
feature test plan.

## 1. Code Clarity & Zero Redundancy

Code is read far more often than it is written.

- **Code is the documentation.** Express intent through domain-accurate
  names, explicit types, and small single-purpose functions.
- **Comments explain *why*, never *what*.** Valid comments document a
  non-obvious invariant, an external protocol quirk, a security constraint,
  or a workaround with its removal condition. Prohibited comments:
  - restating function names, parameter types, or control flow;
  - banner dividers (`// ======== HELPERS ========`);
  - narrative history ("Changed on 2026-12-13 because…"); put history in Git
    commits and lasting decisions in [docs/adr/](adr/README.md);
  - commented-out dead code;
  - undated or contextless `TODO`s (every `TODO` must state the condition or
    issue reference: `TODO(#42): remove once IRT calibration lands`).
- **Delete rather than accumulate.** When code, a feature flag, an internal
  adapter, or a file becomes unused, delete it in the same change. Never keep
  internal compatibility shims or dual-write paths.
- **Restrained abstraction.** Follow the Rule of Three (or wait for the
  second real implementation) before generalizing. Premature frameworks
  create redundancy and indirection without clarity.
- **Module size.** Target under 500 lines per file (including tests). Split
  by responsibility before a file becomes a catch-all utility dump.

---

## 2. Narrow Interfaces (Anti-Wide-Interface Discipline)

Wide interfaces couple callers to capabilities they do not use, make mocking
painful, and hide architectural boundaries.

### Rules

1. **Consumer-defined narrow ports.** Define interfaces around what the
   *caller* needs, not around every method the backing service exposes.
   - Prefer `QuestionReader`, `AttemptWriter`, and `AssetUrlSigner` over a
     monolithic `LearningPlatformRepository` or `StorageManager`.
2. **Never pass God objects across boundaries.** Do not pass an entire
   `AppContext`, `ServiceContainer`, raw database handle, HTTP request, or
   full `Config` struct into domain functions. Pass only the narrow port or
   typed value slice required.
3. **Hide third-party SDKs at the edge.** LLM SDKs, S3/R2 clients, Postgres
   drivers, and Flutter platform plugins must never appear in domain imports
   or public method signatures. Wrap them in thin adapter modules that return
   domain types.
4. **Narrow function signatures.**
   - Avoid boolean parameter traps (`loadQuestions(id, true, false)`). Use
     named parameters (in Dart/Python) or explicit enums/option structs.
   - If more than 3–4 related parameters travel together across multiple
     functions, introduce an immutable value object.
5. **Minimal public surface.** Export only what external packages or callers
   need; keep helpers private to the module. Never re-export entire trees
   blindly (`export *`) across package boundaries.

### Example (Dart)

```dart
// Avoid: wide interface coupled to unrelated concerns and SDK details.
abstract interface class LearningService {
  Future<Question> getQuestion(String id);
  Future<void> saveAttempt(Attempt a);
  Future<String> signR2Url(String bucket, String key);
  Future<String> callOpenAi(Map<String, dynamic> rawPrompt);
}

// Prefer: narrow, consumer-focused ports using domain types only.
abstract interface class QuestionCatalog {
  Future<Question?> findById(QuestionId id);
  Future<List<Question>> findCandidates(CandidateQuery query);
}

abstract interface class AssetUrlSigner {
  Future<Uri> signReadUrl(AssetKey key, {required Duration ttl});
}
```

---

## 3. Explicit State Machines (Anti-Boolean-Soup)

Non-trivial lifecycles must make **illegal states unrepresentable**.

### Anti-pattern to forbid

Never model a lifecycle with independent flags such as:
`isLoading`, `isSubmitting`, `isGraded`, `hasError`, `isRetrying`. Five
booleans create 32 combinations, most of which are invalid and produce subtle
UI glitches, double submissions, or corrupted writes.

### Rules

1. **Model lifecycles as sealed / tagged unions.**
   - In Dart/Flutter: use Dart 3 `sealed class` hierarchies with exhaustive
     `switch` expressions (never add a silent `default:` branch that hides
     unhandled states).
   - In backend services: use typed discriminated unions or explicit status
     enums paired with validated transition tables.
2. **Separate pure transitions from side effects.**
   - A transition function has the shape
     `(CurrentState, Event) -> TransitionResult(NextState, Effects)` (or
     returns an explicit invalid-transition failure).
   - Transition functions perform **no I/O, no clock reads, and no random
     calls**—making every state path trivially unit-testable.
   - Orchestrators/controllers execute emitted effects (API call, LLM request,
     persistence, analytics) and feed completion or failure back as events.
3. **Fail loudly on invalid transitions.**
   - Reject illegal transitions explicitly (typed failure or assertion in
     domain logic) rather than silently mutating partial fields.
4. **Enforce persistent transitions in the database.**
   - Durable workflows (for example, `Attempt`: `created -> submitted ->
     grading -> graded | failed`) must enforce monotonic transitions and
     idempotency atomically in storage (`WHERE status = expected_status`,
     `UNIQUE` idempotency keys, or compare-and-set)—never via check-then-write
     application code.
5. **Re-entrancy & cancellation.**
   - Every async state transition carries a correlation or attempt ID so
     stale responses from an abandoned screen or superseded request are
     discarded rather than overwriting newer state.

### Canonical Duvi state machines

| Workflow | States | Guardrail |
| --- | --- | --- |
| Assessment session (Client) | `Idle -> LoadingQuestion -> Presenting -> Submitting -> ReviewingFeedback -> Completed` (plus `RecoverableError`) | Exhaustive Dart `sealed class`; blocks double submit |
| Attempt grading (Backend) | `Submitted -> Grading -> Graded \| GradingFailed` | Atomic DB CAS transition; idempotent retry by `attempt_id` |
| Course asset cache (Client) | `RemoteOnly -> Downloading(progress) -> Ready(localPath, version) -> Stale -> Failed` | Version-keyed atomic swap; no half-written files |
| AI tutor stream (Client/API) | `Idle -> Streaming(partial) -> Completed \| Cancelled \| TimedOut \| Failed` | Explicit cancellation token; ignores chunks after cancel |

---

## 4. Layering, Models & Error Handling

- **Unidirectional dependencies:**
  `Presentation / HTTP Routes -> Application Use Cases -> Pure Domain <- Infrastructure Adapters (implementing domain ports)`.
  Domain modules import **nothing** from Flutter widgets, HTTP frameworks,
  ORMs, or LLM SDKs.
- **No model leakage:** Map explicitly at every boundary (JSON DTO ↔ Domain
  Entity ↔ DB Row ↔ View Model). Never expose raw database rows or raw LLM
  JSON directly to clients.
- **Explicit error handling:**
  - Never write empty `catch` blocks (`catch (_) {}` or `.catch(() => {})`).
  - Distinguish **domain failures** (typed result/error codes: invalid
    answer, rate limit, budget exceeded) from **unexpected defects**
    (logged with structured context and correlation ID, surfaced safely).
  - Never leak secrets, raw SQL errors, or sensitive student PII into
    client responses or structured logs.
- **Fail closed on configuration:** Missing required environment variables
  must fail fast on startup with a clear error; never fall back to unsafe
  silent defaults.

---

## 5. AI & LLM Engineering Discipline

Duvi is an AI-native system; treat prompts, retrieval, and model calls with
the same rigor as production code.

- **Deterministic core first.** Use deterministic algorithms for adaptive
  difficulty selection, prerequisite checks, deduplication, and objective
  grading. Reserve LLMs for tasks requiring semantic judgment (rubric
  grading, error diagnosis, tutoring, offline tagging/wiki synthesis).
- **Strict boundary validation.** Every LLM response must be parsed and
  validated against an explicit schema before entering domain logic. Treat
  malformed output as a typed recoverable failure with bounded retries.
- **Bounded execution & cost visibility.** Every model call and agentic loop
  must enforce hard caps on timeout, max steps, max output tokens, and
  retries, and record structured usage metrics (model, input/cached/output
  tokens, latency, estimated cost).
- **Prompt injection hygiene.** Learner input, imported questions, and
  external text are untrusted data. Keep system instructions, rubrics, and
  untrusted user payloads strictly separated.
- **Reproducible evaluation.** Prompts, retrieval pipelines, and grading
  rubrics are versioned artifacts. Material changes must be evaluated against
  a curated golden dataset before shipping, rather than judged by ad-hoc
  manual trials.

---

## 6. Testing & Verification

Following Google's testing principles:

- **Test behavior, not implementation details.** Assert observable outcomes
  through public interfaces and state transitions so refactors do not break
  brittle internal mocks.
- **Fast and hermetic.** Unit and contract tests must run offline with zero
  flakiness—no live LLMs, no external networks, no wall-clock sleeps. Inject
  fakes for clocks, random seeds, storage, and model ports.
- **Lowest expressive layer.** Test adaptive math, scoring rules, and state
  transitions as pure unit tests; test persistence invariants against a real
  local database; keep end-to-end tests focused on critical user journeys.
- **Regression-first bug fixes.** Every bug fix ships with a test that fails
  against the buggy code and passes with the fix.
- **Verify before commit.** Run the repository's full verification command
  (format, lint/analyze, typecheck, unit tests) before committing; never
  commit with suppressed warnings or skipped tests.

---

## 7. Code Review (Google CL Standards)

- **Small CLs.** Keep pull requests small, self-contained, and focused on one
  logical change. Separate mechanical refactors from behavior changes.
- **Review order of priority:** Design & boundaries → correctness & state
  transitions → security & data integrity → tests → readability & naming.
- **Style is automated.** Formatting and lint rules are enforced by tools,
  not debated in review comments.
- **Leave the codebase healthier.** Every merged change should improve—or at
  minimum preserve—overall clarity and architectural hygiene.
