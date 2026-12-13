# Duvi

Duvi is a multi-platform AI adaptive learning platform built on Flutter/Dart
and a Python FastAPI modular monolith. It combines a canonical Knowledge Node
hub, LM Wiki / RAG corpus, deterministic adaptive assessment, layered scoring,
targeted course recommendations, and edge-cached media delivery.

## Repository layout

```text
.
├── AGENTS.md                   # Universal rules for humans and coding agents
├── CONTRIBUTING.md             # Contributor workflow and review standards
├── apps/
│   └── client/                 # Flutter (Dart 3) client: sealed state machines, Riverpod, go_router
├── services/
│   └── api/                    # Python 3.13 + FastAPI hexagonal modular monolith (uv, ruff, pyright, pytest)
├── packages/
│   └── contracts/              # Canonical OpenAPI contract exported from services/api
├── knowledge/
│   └── wiki/                   # Versioned LM Wiki concept cards linked by Knowledge Node IDs
├── infra/
│   └── docker-compose.yml      # Local PostgreSQL 16 + pgvector and MinIO (S3-compatible)
├── scripts/
│   ├── export_openapi.py       # Regenerates packages/contracts/openapi.json
│   └── verify.sh               # Unified verification entrypoint
└── docs/
    ├── architecture.md         # System boundaries and dependency rules
    ├── engineering.md          # Engineering standards (interfaces, state machines, AI, testing)
    ├── adr/                    # Architecture Decision Records
    └── agents/
        └── pitfalls.md         # Real mistakes and traps recorded once
```

## Quickstart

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

- [AGENTS.md](AGENTS.md) — Core repository rules and commit conventions
- [CONTRIBUTING.md](CONTRIBUTING.md) — Pull request, review, and commit guide
- [docs/architecture.md](docs/architecture.md) — Architecture blueprint and module boundaries
- [docs/engineering.md](docs/engineering.md) — Detailed engineering standards
- [docs/adr/README.md](docs/adr/README.md) — Architecture Decision Records
- [docs/agents/pitfalls.md](docs/agents/pitfalls.md) — Recorded project pitfalls
