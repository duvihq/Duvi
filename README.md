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
├── knowledge/
│   └── wiki/                   # Versioned LM Wiki concept cards linked by Knowledge Node IDs
├── evals/                      # Golden evaluation set standards for prompts, rubrics, and RAG
├── infra/
│   └── docker-compose.yml      # Local PostgreSQL 16 + pgvector and MinIO (S3-compatible)
├── scripts/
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

Export the OpenAPI contract whenever HTTP schemas change:

```bash
cd services/api && uv run python ../../scripts/export_openapi.py
```

### Local infrastructure (`infra/`)

```bash
docker compose -f infra/docker-compose.yml up -d
```

### Flutter client (`apps/client`)

Requires Flutter 3.24+ / Dart 3.5+. Generate native platform runners once on
first local setup:

```bash
cd apps/client
flutter create . --platforms=ios,android,web,macos
flutter pub get
flutter test
```

## Documentation

- [Design guide](design/README.md) — Brand usage, asset generation and GitHub imagery
- [AGENTS.md](AGENTS.md) — Core repository rules and commit conventions
- [GLOSSARY.md](GLOSSARY.md) — Canonical domain terms and anti-synonyms
- [CONTRIBUTING.md](CONTRIBUTING.md) — Pull request, review, and commit guide
- [SECURITY.md](SECURITY.md) — Security invariants and disclosure policy
- [docs/architecture.md](docs/architecture.md) — Architecture blueprint and module boundaries
- [docs/engineering.md](docs/engineering.md) — Detailed engineering standards
- [docs/ci.md](docs/ci.md) — CI checks, workflow invariants, and branch protection rules
- [evals/README.md](evals/README.md) — Golden evaluation suite principles
- [docs/adr/README.md](docs/adr/README.md) — Architecture Decision Records
- [docs/agents/pitfalls.md](docs/agents/pitfalls.md) — Recorded project pitfalls
