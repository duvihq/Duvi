# Architecture Blueprint

This document defines Duvi's foundational architecture, core domain boundaries,
and target monorepo layout. It distinguishes **decided boundaries** from
**open stack choices** so early scaffolding stays clean without over-committing
volatile details.

> **Status:** Walking-skeleton scaffolded (`apps/client`, `services/api`,
> `packages/contracts`, `knowledge/`, `infra/`). Update this document in the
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

The planner's offline checkpoint questions link each gate to a node and a
local review lesson. A learner must answer both steps correctly to earn
the active gate's XP. Completed gates remain available for unscored replay.
Only the next variant index is new in each track's local progress snapshot.
Missing or invalid indices start at zero. Answers stay in the dialog and
never enter quiz history, the daily time budget or model requests.

### 2.2 Hybrid Retrieval & Adaptive Engine

| Concern | Mechanism | Why |
| --- | --- | --- |
| Next-question selection (online) | Deterministic `AdaptiveSelector` over structured mastery + difficulty + spacing rules (upgradable to Elo/BKT/IRT) | Millisecond latency, deterministic difficulty control, zero hallucination, reproducible deduplication |
| Concept & similar-question lookup | Hybrid search (structured filters + full-text + vector embeddings over PostgreSQL/`pgvector`) | Single operational database; supports semantic similarity without a separate vector cluster |
| Offline curation & tagging | LLM pipeline producing structured tags, difficulty estimates, and LM Wiki cards (validated before publish) | Keeps latency and model cost off the hot student path |
| Subjective grading & tutoring | Rubric-constrained LLM calls grounded in LM Wiki cards, validated against strict output schemas | High pedagogical quality with bounded cost and measurable accuracy |

The LM Wiki's independently managed PostgreSQL index stores immutable card
versions and model-specific embeddings, linked to Knowledge Nodes by ID.
It does not require assessment tables or content packs to be installed.
See [ADR-0004](adr/0004-chinese-wiki-retrieval.md) for ranking and evaluation.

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
- **Paper read host:** Uploads use the internal `STORAGE_ENDPOINT`. An
  optional `STORAGE_PUBLIC_ENDPOINT` is the HTTPS host signed into paper
  `read_url` values. See [api-persistence.md](api-persistence.md).
- **Client-side cache boundary:** The Flutter client accesses course media
  through a local cache state machine (`RemoteOnly -> Downloading -> Ready ->
  Stale`) so offline/weak-network playback and prefetching remain isolated
  from UI widgets.

### 2.4 Local daily study progress

The two math tracks share one daily budget. The Flutter client uses
`LearningProgress` to save `duvi.progress.v1.study` on this device. Its
allowlist contains the local calendar date, budget in minutes, confirmed
chapter, estimated minutes spent, and task names completed today, skipped
today or covered on previous days of the current round.

A paper can temporarily reopen tasks. Saving removes that overlay and keeps
the reusable work. Paper content and IDs, answers, reports, learner identity
and scores are excluded. Only `QuizHistoryStore` supplies quiz evidence.
The calendar rolls over at local midnight, on app resume and before actions.
The forecast covers the current round. A new round starts on the day after
all applicable tasks have been completed. Unavailable device storage keeps
progress for the current session only. If the initial read fails, the app
shows a session-only warning and does not write defaults over unread data.
After a failed write the app keeps the newest unsaved snapshot per section
in memory. An explicit retry writes only affected sections through the
same serialized queue. The notice clears once those writes succeed.
Quiz history has its own storage and recovery controls.

A preferences reload replaces the plugin's entire in-memory cache. The client
serializes history reads, updates and clears with progress writes through
one queue per shared preferences cache. A failure releases the queue.
This protects against overlapping operations in the running app. Separate
tabs and devices do not share a transaction or synchronize progress.

---

## 3. Monorepo Layout & Dependency Rules

Application code lives in a modular monorepo with strict unidirectional
dependencies enforced by automated tests (`services/api/tests/policy/test_repo_rules.py`):

```text
Duvi/
├── apps/
│   └── client/                # Flutter (Dart 3.5+): Riverpod + go_router
│       └── lib/
│           ├── core/
│           │   ├── domain/    # Sealed state machines (assessment, media cache)
│           │   └── ports/     # Narrow consumer-defined interfaces
│           └── features/      # Feature-first: planner, video, paper, byok, assessment, quiz, settings
├── services/
│   └── api/                   # Python 3.13 + FastAPI modular monolith (uv)
│       └── src/duvi_api/
│           ├── domain/        # Pure logic: state machines, adaptive selector, grading, narrow ports
│           ├── application/   # Use cases orchestrating ports
│           ├── infrastructure/# Storage URL signer, config, in-memory/Postgres adapters
│           └── interfaces/    # Thin FastAPI routes + explicit Pydantic DTOs
├── packages/
│   └── contracts/             # Canonical OpenAPI contract (openapi.json)
├── knowledge/                 # Versioned LM Wiki concept cards
├── infra/                     # docker-compose (Postgres 16 + pgvector + MinIO)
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

## 4. Decided Stack & Remaining Open Decisions

See [ADR-0002](adr/0002-tech-stack-flutter-and-python-fastapi.md) for the
accepted Flutter/Dart + Python FastAPI stack. Remaining open choices to record
as ADRs before production launch:

1. **Primary target region & edge vendor** (Cloudflare R2 + Edge CDN vs.
   domestic OSS/COS + CDN).
2. **Initial curriculum vertical & question modality** (math/STEM formulas,
   language audio/speech, coding exercises, or general assessment).
3. **Client local persistence package** (e.g., Drift/SQLite for offline course
   and question caching).
