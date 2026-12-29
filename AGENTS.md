# AGENTS.md

Rules for humans and AI coding agents working on **Duvi**. Keep this file
concise (under 150 lines): only universal invariants live here. Deep guides
belong in `docs/`; add a rule only when automated checks cannot enforce it or
when a review pattern keeps recurring.

## Project

Duvi is a multi-platform AI adaptive learning platform built around a
Flutter/Dart client (`apps/client`), a Python FastAPI modular monolith
(`services/api`), a shared OpenAPI contract (`packages/contracts`), an LM
Wiki / RAG knowledge base (`knowledge/`), and local Postgres+pgvector /
MinIO infrastructure (`infra/`).

Run `./scripts/verify.sh` before every commit (`ruff`, `pyright` strict,
`pytest` including architecture/repo policy checks, and `flutter analyze` /
`flutter test` when Flutter is installed). See [README.md](README.md) and
[docs/architecture.md](docs/architecture.md).

## Language

Write everything in English: code, identifiers, comments, commit messages,
pull request titles and descriptions, issues, documentation, and file or
directory names (ASCII only).

The only exceptions are inherently non-English user-facing content:
- localized UI message catalogs (i18n);
- curriculum data, questions, or test fixtures that belong to a non-English
  subject.

## Where to read

| Changing… | Read |
| --- | --- |
| what to build next, scope boundaries, or product acceptance criteria | [docs/product/prd.md](docs/product/prd.md) |
| domain terms, naming, or schema concepts | [GLOSSARY.md](GLOSSARY.md) |
| system boundaries, modules, data flow, storage, or retrieval | [docs/architecture.md](docs/architecture.md) |
| interfaces, state machines, error handling, AI boundaries, or testing | [docs/engineering.md](docs/engineering.md) |
| prompts, rubrics, or retrieval quality | [evals/README.md](evals/README.md) |
| CI workflows, required checks, or branch protection | [docs/ci.md](docs/ci.md) |
| security boundaries or vulnerability handling | [SECURITY.md](SECURITY.md) |
| why an architectural choice exists before proposing to change it | [docs/adr/README.md](docs/adr/README.md) |
| anything at all | [docs/agents/pitfalls.md](docs/agents/pitfalls.md) (mistakes already made once) |

## Core engineering principles

1. **Design complete, implement restrained.** Make module boundaries,
   dependency direction, and data flow explicit before coding. Do not add an
   abstraction until its second real use case appears.
2. **Zero redundant code.** Keep modules small and single-purpose (target
   under 500 lines per file, tests included). Delete dead code, unused files,
   and obsolete internal shims in the same change.
3. **Code is the documentation.** Prefer clear names, explicit types, and
   small functions over comments. Write a comment only for a non-obvious
   *why* (an invariant, constraint, trade-off, or workaround with its removal
   condition). Never narrate what the code does, restate types, leave
   commented-out code, or write undated/contextless `TODO`s.
4. **Narrow interfaces only.** Consumers depend on the smallest interface
   they actually need—never pass God objects, raw SDK/DB clients, or bloated
   config bags across layers. Hide third-party SDKs (LLM, storage, database,
   platform plugins) behind thin adapter ports. Avoid boolean-flag parameter
   traps. See [docs/engineering.md](docs/engineering.md).
5. **Explicit state machines.** Never represent a lifecycle with ad-hoc
   boolean flags (`isLoading`, `isSubmitting`, `hasError`, `isDone`). Model
   every non-trivial workflow (assessment session, attempt grading, media
   sync, AI streaming) as a sealed/tagged union state machine with exhaustive
   transitions. Keep state transitions pure and deterministic; execute side
   effects at the edges. See [docs/engineering.md](docs/engineering.md).
6. **Models do not leak across boundaries.** Separate protocol/DTO, domain,
   persistence, and UI models. Validate every external payload—especially LLM
   outputs—against a strict schema before it enters domain logic.
7. **Checks are the rules.** Automate every enforceable convention (format,
   lint, static analysis, types, tests). Fix the root cause, never weaken a
   check, skip a test, or raise a timeout without documented justification.
   Never leave an empty `catch`.

## AI & domain invariants

- **Deterministic core, LLM judgment shell.** Adaptive question selection and
  objective grading use deterministic algorithms over structured data. LLMs
  and LM Wiki / RAG handle semantic tagging, retrieval augmentation,
  rubric-based subjective grading, and tutoring.
- **Knowledge Node is the hub.** Questions, learner mastery state, LM Wiki
  cards, and course lessons link through canonical Knowledge Node IDs.
- **Bound every model call.** Every LLM loop has explicit step, token,
  timeout, and cost limits. Prompt and rubric changes are verified against
  reproducible evaluation cases.
- **Decouple media storage.** Store only logical `asset_key`s and versions in
  the database—never vendor-specific URLs or binary blobs. Serve media via an
  abstracted storage/CDN port.
- **Hermetic tests.** Unit and integration tests never call live LLMs, cloud
  storage, or external networks. Use fakes at the port boundary. Every bug fix
  ships with a regression test that fails without the fix.

## Repository hygiene

- Never commit secrets, credentials, or `.env` files. Only `.env.example` with
  empty placeholders belongs in git.
- Never commit build outputs, caches, or personal tool files
  (`.claude/settings.local.json`, `.claude/worktrees/`, `CLAUDE.local.md`,
  `.cursor/`, `.codex-remote/`, `.local/`).
- When a new tool writes files into the repo, update `.gitignore` in the same
  change.
- Stage paths explicitly and inspect `git status` and `git diff --cached`
  before committing; never run `git add -A` blindly.
- If a secret is ever committed, stop immediately and notify the maintainer
  (rotate the credential and rewrite history).

## Git workflow & commits

- Keep changes small and focused: one logical change per commit and per pull
  request (Google Small CLs).
- Once CI is active, branch from an up-to-date `main`
  (`<type>/<short-kebab-description>`) and merge via pull request only when
  checks pass; delete merged branches and clean up agent worktrees.
- Follow [Conventional Commits](https://www.conventionalcommits.org/):
  - `<type>(<optional scope>): <subject>`
  - Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`,
    `build`, `ci`, `chore`, `revert`.
  - Imperative mood, lowercase start, no trailing period, max 72 characters.
  - Optional body wrapped at 72 characters explaining *what* and *why*.
- Keep commits authored under the contributor's Git identity. Prefer
  omitting AI attribution trailers and tool-generated banners in commits and
  PR descriptions (preferred, not hard-blocked).

## Pitfalls & decisions

- Record significant architectural decisions as numbered ADRs in
  [docs/adr/](docs/adr/README.md) in the same change.
- When a real bug, framework quirk, or tooling trap costs time to diagnose,
  record it concisely in [docs/agents/pitfalls.md](docs/agents/pitfalls.md)—and
  promote it into an automated check whenever possible.
