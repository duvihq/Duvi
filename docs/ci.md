# CI & Branch Protection Rules

Continuous Integration rules for **Duvi**. Automated checks are the primary
enforcement layer for repository hygiene, code quality, architectural
boundaries, and security invariants.

## 1. Required Checks on `main`

Configure GitHub branch protection / rulesets on `main` to require pull
requests and all of the following status checks before merge:

| Check name | Scope | What it enforces |
| --- | --- | --- |
| `Backend & Policy Checks` | `services/api`, `evals/`, `scripts/`, `docs/`, `packages/contracts/` | `ruff format --check`, `ruff check`, `pyright` (strict), `pytest` (unit + integration + AST/doc/OpenAPI/workflow policy tests), frozen offline evaluation, `shellcheck scripts/*.sh` |
| `Flutter Client Checks` | `apps/client` | `flutter pub get`, `flutter analyze --fatal-infos --fatal-warnings`, `flutter test` |
| `Conventional Commits` | Pull requests | Every PR commit subject and the PR title conform to Conventional Commits (`scripts/check_commits.py`) |

## 2. Workflow Invariants (Enforced by Policy Tests)

Every workflow under `.github/workflows/` must satisfy:

1. **Least-privilege permissions.** Set `permissions: {}` at workflow top
   level and grant only the minimum required scopes per job (typically
   `contents: read`).
2. **No persisted checkout tokens.** Every `actions/checkout` step sets
   `persist-credentials: false`.
3. **Bounded execution.** Every job sets an explicit `timeout-minutes` ceiling
   (10 minutes for backend/commits, 15 minutes for Flutter).
4. **Smart concurrency.** Workflow runs share group
   `${{ github.workflow }}-${{ github.ref }}` with
   `cancel-in-progress: ${{ github.ref != 'refs/heads/main' }}` so superseded
   PR pushes cancel immediately while every commit on `main` completes.
5. **Frozen installs.** Lockfiles (`services/api/uv.lock`) are installed with
   `--frozen` in CI to guarantee reproducible builds.
6. **Hermetic PR checks.** PR CI never calls live LLMs, external cloud
   storage, or production databases. Live model evaluations belong in manual
   or scheduled workflows with explicit spend caps ([evals/README.md](../evals/README.md)).

## 3. Merge, Hooks & Branch Hygiene

- Branch from an up-to-date `main` using `<type>/<short-kebab-description>`.
- Prefer **rebase merge** or **squash merge** so `main` history stays linear
  and every commit follows Conventional Commits.
- Enable **automatically delete head branches** after merge (reinforced by
  `.github/workflows/cleanup-merged-branches.yml` for merged remote branches).
- Install repository Git hooks once per clone via `./scripts/install-hooks.sh`:
  - `.githooks/pre-push` blocks accidental direct pushes to `main`.
  - `.githooks/post-merge` runs `scripts/cleanup-merged.sh` after updating
    `main` to remove merged/gone local branches and clean worktrees.
  - `.claude/settings.json` hooks agent `Bash` merge commands to run
    `scripts/cleanup-merged.sh --remote --quiet` automatically.
- Never silence a failing check by skipping tests, raising timeouts without
  justification, or loosening lint/type rules; fix the root cause.
- Dependency bumps go through [Dependabot](../.github/dependabot.yml) with a
  7-day release cooldown.

## 4. Unsigned release candidates

[`.github/workflows/release.yml`](../.github/workflows/release.yml) builds
unsigned candidates through [`scripts/build-release.sh`](../scripts/build-release.sh).
Top-level permissions stay empty, and the build job has `contents: read` only.

Versions are `MAJOR.MINOR.PATCH` for a stable candidate and
`MAJOR.MINOR.PATCH-beta` for a beta candidate. Candidate file names and
`SHA256SUMS.txt` include the beta label. Flutter receives the numeric
`MAJOR.MINOR.PATCH` as the build name and a positive integer build number,
so the Apple, Windows, and Android version fields stay valid.

A pull request that changes the workflow or the build script packages
`0.1.1-beta`. A manual run uses the version and build number inputs
(default `0.1.1-beta` and build `2`). A `v*` tag uses the tag name with
the leading `v` removed, which accepts both `v0.1.1` and `v0.1.1-beta`.

The staged iOS bundle identifier and Android application ID are both
`ai.duvi.app`. The Android Kotlin namespace stays aligned with the generated
activity. Keep signing keys and provisioning profiles outside the repository.
CI builds unsigned candidates and never uploads to either store.

The staged Android release manifest includes `android.permission.INTERNET`
exactly once. Both macOS sandbox entitlements allow outgoing
`com.apple.security.network.client` connections. Flutter's generated
release project does neither, so a packaged client could not reach the API.

Optional public client settings are the repository variables
`DUVI_API_ORIGIN`, `DUVI_KEYCLOAK_ISSUER`, and `DUVI_KEYCLOAK_CLIENT_ID`.
The workflow forwards them as `--dart-define` values only when all three
are set. Use an API origin without a path because the client resolves
routes from the root. The Keycloak issuer can include its realm path.
Use HTTPS without credentials, a query, or a fragment.
HTTP is accepted only for `localhost`, `127.0.0.1`, and `::1`. The client
id is a public identifier, not a secret. Omit all three to keep the
offline client, which leaves sign-in unconfigured. Do not store secrets
in these variables.
