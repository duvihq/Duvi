# Duvi

Duvi is a multi-platform AI adaptive learning platform built on Flutter/Dart.
It combines a structured knowledge bank and LM Wiki / RAG layer with
adaptive question delivery, hybrid scoring, personalized course
recommendations, and edge-cached media delivery.

> **Status:** Early initialization. Repository governance, engineering
> standards, and foundational architecture decisions are established;
> application scaffolding is next.

## Core capabilities (planned)

- **Multi-platform client (Flutter / Dart):** Responsive learning experience
  across mobile, tablet, web, and desktop with local caching.
- **Knowledge hub & LM Wiki / RAG:** Canonical knowledge graph connecting
  questions, structured LM Wiki concept cards, learner mastery state, and
  course lessons.
- **Hybrid adaptive assessment:** Deterministic adaptive selection for low
  latency and precision difficulty control, paired with LLM + RAG for
  semantic search, tagging, error diagnosis, and tutoring.
- **Layered scoring & course recommendation:** Deterministic grading for
  objective items, rubric-guided LLM grading for subjective work, feeding a
  unified mastery model that recommends targeted lessons.
- **Decoupled media & edge delivery:** Metadata separated from binary course
  assets via S3-compatible object storage and CDN edge caching.

## Repository layout

Current structure:

```text
.
├── AGENTS.md                 # Universal rules for humans and coding agents
├── CONTRIBUTING.md           # Contributor workflow and review standards
├── README.md                 # Project overview
├── .env.example              # Environment variable contract (placeholders only)
├── .editorconfig             # Cross-editor formatting defaults
├── .gitattributes            # Line-ending and diff normalization
└── docs/
    ├── architecture.md       # System boundaries and planned monorepo layout
    ├── engineering.md        # Engineering standards (interfaces, state machines, AI, testing)
    ├── adr/                  # Architecture Decision Records
    └── agents/
        └── pitfalls.md       # Real mistakes and traps recorded once
```

See [docs/architecture.md](docs/architecture.md) for the planned application
monorepo layout (`apps/`, `services/`, `packages/`, `knowledge/`, `infra/`).

## Documentation

- [AGENTS.md](AGENTS.md) — Core repository rules and commit conventions
- [CONTRIBUTING.md](CONTRIBUTING.md) — Pull request, review, and commit guide
- [docs/architecture.md](docs/architecture.md) — Architecture blueprint and module boundaries
- [docs/engineering.md](docs/engineering.md) — Detailed engineering standards
- [docs/adr/README.md](docs/adr/README.md) — Architecture Decision Records
- [docs/agents/pitfalls.md](docs/agents/pitfalls.md) — Recorded project pitfalls
