# Architecture Decision Records

Durable technical decisions for **Duvi**: what was chosen, what alternatives
were weighed, and why. Add a new numbered record (`NNNN-short-title.md`) in
the same pull request that introduces a significant architectural choice.

Never delete an old record—amend it or mark it `Superseded by NNNN` when a
decision changes.

## Template

Each ADR includes:

- **Status:** Proposed | Accepted | Amended | Superseded by NNNN
- **Date:** YYYY-MM-DD
- **Context:** the constraints and forces behind the decision
- **Decision:** what we chose and what we explicitly rejected
- **Consequences:** trade-offs, invariants, and follow-up work

## Index

| ADR | Decision | Status |
| --- | --- | --- |
| [0001](0001-hybrid-adaptive-retrieval-and-knowledge-hub.md) | Knowledge Node hub, hybrid adaptive retrieval, and decoupled edge media storage | Accepted |
| [0002](0002-tech-stack-flutter-and-python-fastapi.md) | Multi-platform Flutter/Dart client and Python FastAPI modular monolith | Accepted |
| [0003](0003-study-desk-preview.md) | Study Desk preview and product decision log | Accepted for preview |
| [0004](0004-chinese-wiki-retrieval.md) | Versioned Chinese LM Wiki and hybrid retrieval | Accepted |
| [0005](0005-byok-workbuddy-and-plan-first-architecture.md) | Plan-first navigation, adaptive video studio, instant paper analysis, and BYOK (WorkBuddy) | Accepted |
