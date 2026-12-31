# Security Policy

## Reporting a Vulnerability

Do **not** open a public GitHub issue for security vulnerabilities.

Report security issues privately via GitHub Security Advisories on this
repository (or contact the maintainer directly). Include:

- affected component (`apps/client`, `services/api`, `infra/`, or CI);
- clear reproduction steps or proof of concept;
- expected impact (data exposure, prompt injection, auth bypass, storage URL
  leakage).

## Security Boundaries

Duvi enforces the following baseline invariants:

1. **Secrets stay out of git and client bundles.** API keys, database URLs,
   and storage signing secrets live only in runtime secret stores or local
   git-ignored `.env` files. Only empty placeholders belong in `.env.example`.
2. **Untrusted input isolation.** Learner answers, imported questions, and
   external text are treated as untrusted data—strictly separated from system
   prompts and grading rubrics, and validated against explicit schemas at
   every boundary.
3. **No shell injection or dynamic code execution.** Backend code never runs
   `shell=True`, `os.system`, `eval`, or `exec` (enforced by automated AST
   policy tests).
4. **Scoped media access.** Course media and captured paper pages are stored
   behind logical `AssetKey`s in a private bucket and served through
   short-lived signed URLs rather than public bucket listings or static
   vendor credentials. A presigned read is signed for the host the client
   requests. Do not log signed URLs, storage signing keys, or bearer tokens.
5. **Supply-chain hygiene.** Dependency updates use a 7-day cooldown in
   Dependabot, and GitHub Actions workflows default to least-privilege
   permissions (`permissions: {}` with per-job grants and
   `persist-credentials: false`).
