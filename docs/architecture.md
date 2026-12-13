# Architecture Blueprint

This document defines Duvi's foundational architecture, core domain boundaries,
and target monorepo layout. It distinguishes **decided boundaries** from
**open stack choices** so early scaffolding stays clean without over-committing
volatile details.

> **Status:** Foundation blueprint (pre-scaffold). Update this document in the
> same change whenever module boundaries, data ownership, or storage contracts
> evolve.

---

## 1. Core Learning Loop

Duvi operates as a closed, adaptive learning loop centered on canonical
**Knowledge Nodes**:

```text
  [Knowledge Node Hub]
     ├── Questions (structured metadata + difficulty + rubrics)
     ├── LM Wiki Cards (canonical concept notes for RAG & tutoring)
     ├── Courses / Lesson Slices (ordered remediation media)
     └── Learner Mastery State (per-learner proficiency & history)

  Loop:
  1. AdaptiveSelector picks next question deterministically
         │
         ▼
  2. Learner submits attempt (Flutter multi-platform client)
         │
         ▼
  3. GradingPipeline scores attempt
     - Objective items  -> deterministic grader
     - Subjective items -> Rubric + schema-validated LLM Judge
         │
         ▼
  4. MasteryEngine updates per-node mastery & error tags
         │
         ├──► Next adaptive question (loop)
         ├──► CourseRecommender ranks remedial lessons by weak/prerequisite nodes
         └──► AiTutor explains mistakes grounded in LM Wiki cards
```

---

## 2. Architectural Decisions & Boundaries

See [ADR-0001](adr/0001-hybrid-adaptive-retrieval-and-knowledge-hub.md) for
the full rationale.

### 2.1 Knowledge Node as the Single Hub

Every learning artifact (`Question`, `MasteryState`, `WikiCard`, `Lesson`)
references canonical `KnowledgeNodeId`s and prerequisite edges. This prevents
fragmented taxonomies between the question bank, RAG corpus, and course
catalog.

### 2.2 Hybrid Retrieval & Adaptive Engine

| Concern | Mechanism | Why |
| --- | --- | --- |
| Next-question selection (online) | Deterministic `AdaptiveSelector` over structured mastery + difficulty + spacing rules (upgradable to Elo/BKT/IRT) | Millisecond latency, deterministic difficulty control, zero hallucination, reproducible deduplication |
| Concept & similar-question lookup | Hybrid search (structured filters + full-text + vector embeddings over PostgreSQL/`pgvector`) | Single operational database; supports semantic similarity without a separate vector cluster |
| Offline curation & tagging | LLM pipeline producing structured tags, difficulty estimates, and LM Wiki cards (validated before publish) | Keeps latency and model cost off the hot student path |
| Subjective grading & tutoring | Rubric-constrained LLM calls grounded in LM Wiki cards, validated against strict output schemas | High pedagogical quality with bounded cost and measurable accuracy |

### 2.3 Media & Edge Delivery

Course lessons contain rich media (video, audio, interactive decks, images,
formulas) that are read-heavy and latency-sensitive across devices:

- **Metadata vs. binary split:** Relational tables store course structure,
  lesson-to-knowledge mappings, versions, and logical `asset_key`s (for
  example, `courses/<course-id>/v1/lesson-01.mp4`). Raw binaries and
  vendor-specific URLs are never persisted in the database.
- **Narrow storage ports:** Services interact only with `AssetUploader` and
  `AssetUrlSigner` backed by S3-compatible object storage (local MinIO in
  development; Cloudflare R2 or cloud OSS/S3 + Edge CDN in production).
- **Client-side cache boundary:** The Flutter client accesses course media
  through a local cache state machine (`RemoteOnly -> Downloading -> Ready ->
  Stale`) so offline/weak-network playback and prefetching remain isolated
  from UI widgets.

---

## 3. Target Monorepo Layout (Planned)

Application code will be scaffolded into a modular monorepo with strict
unidirectional dependencies:

```text
Duvi/
├── apps/
│   └── client/                # Flutter (Dart 3): iOS, Android, iPad, Web, Desktop
│       └── lib/
│           ├── core/          # Narrow ports, error/result types, storage/network adapters
│           └── features/      # Feature-first: assessment, diagnosis, courses, tutor
├── services/
│   └── api/                   # Modular monolith backend (no premature microservices)
│       ├── domain/            # Pure logic: state machines, adaptive selector, grading rules
│       ├── application/       # Use cases orchestrating ports
│       ├── infrastructure/    # Postgres/pgvector, S3 storage, LLM provider adapters
│       └── interfaces/        # Thin HTTP/WebSocket handlers + DTO validation
├── packages/
│   └── contracts/             # Shared OpenAPI / JSON Schemas (single source of truth)
├── knowledge/                 # Versioned LM Wiki cards & seed curricula
├── infra/                     # Local docker-compose (Postgres + pgvector + MinIO)
└── docs/                      # Architecture, engineering standards, ADRs, pitfalls
```

### Dependency Rules

1. `domain/` depends on **nothing** outside standard libraries.
2. `application/` depends on `domain/` and narrow port interfaces only.
3. `infrastructure/` implements domain/application ports and is the **only**
   layer allowed to import database, LLM, or cloud storage SDKs.
4. `interfaces/` (HTTP routes / Flutter UI widgets) are thin adapters that
   validate inputs, dispatch to use cases or state machines, and render
   explicit view models / DTOs.
5. `packages/contracts/` owns wire schemas shared between client and backend;
   neither side duplicates wire definitions by hand.

---

## 4. Open Decisions (Pending ADRs)

The following choices are intentionally deferred until the walking skeleton
is initialized and will be recorded in `docs/adr/` once decided:

1. **Backend runtime & language** (e.g., Python FastAPI vs. TypeScript).
2. **Primary target region & edge vendor** (Cloudflare R2 + Edge CDN vs.
   domestic OSS/COS + CDN).
3. **Initial curriculum vertical & question modality** (math/STEM formulas,
   language audio/speech, coding exercises, or general assessment).
4. **Flutter state management & local persistence stack** (e.g., Riverpod +
   `go_router` + Drift/SQLite).
