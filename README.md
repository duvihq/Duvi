# Duvi

Duvi is a multi-platform AI adaptive learning platform built on Flutter/Dart
and a Python FastAPI modular monolith. It combines a canonical Knowledge Node
hub, LM Wiki / RAG corpus, deterministic adaptive assessment, layered scoring,
targeted course recommendations, and edge-cached media delivery.

## Repository layout

```text
.
├── AGENTS.md                   # Universal rules for humans and coding agents
├── CLAUDE.md                   # Delegates to AGENTS.md + lean agent run habits
├── CONTRIBUTING.md             # Contributor workflow and review standards
├── GLOSSARY.md                 # Canonical domain vocabulary
├── SECURITY.md                 # Security boundaries and disclosure policy
├── .claude/
│   └── settings.json           # Project agent hook for post-merge branch/worktree cleanup
├── .githooks/
│   ├── post-merge              # Prunes merged branches and clean worktrees after updating main
│   └── pre-push                # Blocks accidental direct pushes to main
├── apps/
│   └── client/                 # Flutter (Dart 3) client: sealed state machines, Riverpod, go_router
├── design/                     # Brand artwork, design tokens and asset exports
├── services/
│   └── api/                    # Python 3.13 + FastAPI hexagonal modular monolith (uv, ruff, pyright, pytest)
├── packages/
│   └── contracts/              # Canonical OpenAPI contract exported from services/api
├── knowledge/                  # LM Wiki authoring and storage conventions
├── evals/                      # Golden evaluation set standards for prompts, rubrics, and RAG
├── infra/
│   └── docker-compose.yml      # Local PostgreSQL 16 + pgvector and MinIO (S3-compatible)
├── scripts/
│   ├── build-release.sh        # Unsigned multi-platform release candidates
│   ├── build_release.py        # Version checks, native versions, and checksums
│   ├── check_commits.py        # Conventional Commits validator for CI and local checks
│   ├── cleanup-merged.sh       # Removes merged/gone local & remote branches and clean worktrees
│   ├── export_openapi.py       # Regenerates packages/contracts/openapi.json
│   ├── fails-without.sh        # Proves a regression test fails against base before the fix
│   ├── hook-post-merge-cleanup.sh # PostToolUse agent hook wrapper for cleanup-merged.sh
│   ├── install-hooks.sh        # Activates .githooks/ via git core.hooksPath
│   └── verify.sh               # Unified verification entrypoint
└── docs/
    ├── architecture.md         # System boundaries and dependency rules
    ├── engineering.md          # Engineering standards (interfaces, state machines, AI, testing)
    ├── adr/                    # Architecture Decision Records
    └── agents/
        └── pitfalls.md         # Real mistakes and traps recorded once
```

## Quickstart

### Install Git hooks (once per clone)

```bash
./scripts/install-hooks.sh
```

### Verify everything

```bash
./scripts/verify.sh
```

### Backend (`services/api`)

Requires [uv](https://docs.astral.sh/uv/) and Python 3.12–3.13.

```bash
cd services/api
uv sync --dev
uv run uvicorn duvi_api.interfaces.http.app:app --reload
```

Export the shared contracts whenever HTTP or persistence DTO schemas change:

```bash
cd services/api && uv run python ../../scripts/export_openapi.py
```

### Local infrastructure (`infra/`)

```bash
docker compose -f infra/docker-compose.yml up -d
```

See [phase-one persistence contracts](docs/api-persistence.md) for migrations,
local integration tests, and the contracts downstream learning blocks use.

### Flutter client (`apps/client`)

Use Flutter 3.50.3. Generate platform runners in a disposable copy of the
client. The generated projects are not source files; the branded web entry
point in `apps/client/web/index.html` is kept in source and should not be
overwritten:

```bash
stage="$(mktemp -d)"
cp -R apps/client "$stage/client"
cd "$stage/client"
flutter create . --project-name duvi --org ai.duvi --platforms=ios,android,web,macos --no-pub
flutter pub get
flutter test
flutter run -d chrome
```

Before running on Apple platforms, configure the newly generated projects
from the same directory. The default runners lack mandatory iOS privacy
descriptions and macOS file access. Run this after every regeneration:

```bash
python3 - <<'PY'
from pathlib import Path
import plistlib

def update(filename, values):
    path = Path(filename)
    settings = plistlib.loads(path.read_bytes())
    settings.update(values)
    path.write_bytes(plistlib.dumps(settings, sort_keys=False))

update("ios/Runner/Info.plist", {
    "NSCameraUsageDescription": "Photograph a paper for local review.",
    "NSPhotoLibraryUsageDescription": "Choose paper photos for local review.",
})
for config in ("DebugProfile", "Release"):
    update(f"macos/Runner/{config}.entitlements", {
        "com.apple.security.files.user-selected.read-only": True,
        "com.apple.security.network.client": True,
    })
PY
```

### Unsigned release candidates

`scripts/build-release.sh` packages unsigned candidates for the platforms
this host can build. `--version` is `MAJOR.MINOR.PATCH` or
`MAJOR.MINOR.PATCH-beta`. The beta label is included in candidate file
names and `SHA256SUMS.txt`. The version embedded in the app is the numeric
`MAJOR.MINOR.PATCH` and a positive `--build-number`, which keeps Apple,
Windows, and Android version fields valid. The Android release manifest
includes internet access once, and both macOS sandbox entitlements allow
outgoing network connections. Optional public settings `DUVI_API_ORIGIN`,
`DUVI_KEYCLOAK_ISSUER`, and `DUVI_KEYCLOAK_CLIENT_ID` are forwarded as
dart-defines only when all three are set; omit them to keep the offline
client. [CI](docs/ci.md) describes how pull requests, tags, and manual
runs choose the version and those repository variables.

## Documentation

- [Changelog](CHANGELOG.md) — Beta changes and known limitations
- [Design guide](design/README.md) — Brand usage, asset generation and GitHub imagery
- [AGENTS.md](AGENTS.md) — Core repository rules and commit conventions
- [docs/product/prd.md](docs/product/prd.md) — Product requirements and scope
- [GLOSSARY.md](GLOSSARY.md) — Canonical domain terms and anti-synonyms
- [CONTRIBUTING.md](CONTRIBUTING.md) — Pull request, review, and commit guide
- [SECURITY.md](SECURITY.md) — Security invariants and disclosure policy
- [docs/architecture.md](docs/architecture.md) — Architecture blueprint and module boundaries
- [docs/engineering.md](docs/engineering.md) — Detailed engineering standards
- [docs/ci.md](docs/ci.md) — CI checks, workflow invariants, and branch protection rules
- [evals/README.md](evals/README.md) — Golden evaluation suite principles
- [docs/adr/README.md](docs/adr/README.md) — Architecture Decision Records
- [docs/agents/pitfalls.md](docs/agents/pitfalls.md) — Recorded project pitfalls
