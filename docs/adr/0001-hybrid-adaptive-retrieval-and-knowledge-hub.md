# ADR-0001: Hybrid Adaptive Retrieval, Knowledge Node Hub, and Decoupled Media Storage

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

Duvi is a multi-platform AI learning platform (Flutter/Dart client) whose
core loop delivers difficulty-adaptive questions, grades learner attempts,
recommends remedial courses, and provides AI tutoring grounded in an LM
Wiki / RAG knowledge base. Course lessons include rich media that must load
quickly across mobile, tablet, web, and desktop devices.

Two early design mistakes are common in AI education products:

1. Routing online adaptive question selection directly through an LLM or pure
   vector search—causing high latency, non-deterministic difficulty control,
   duplicate items, and unnecessary inference cost.
2. Tightly coupling course metadata to vendor-specific storage URLs or
   maintaining separate taxonomies across the question bank, RAG corpus, and
   course catalog.

## Decision

1. **Make Knowledge Nodes the canonical hub.** Questions, learner mastery
   state, LM Wiki concept cards, and course lessons all reference canonical
   `KnowledgeNodeId`s and prerequisite edges.
2. **Use deterministic algorithms for online adaptive selection and objective
   grading.** Place selection behind a narrow `AdaptiveSelector` port so we
   can start with simple mastery + difficulty + spacing rules (Elo / rule
   weights) and later upgrade to BKT/IRT/CAT without changing callers.
3. **Use LLMs and LM Wiki / RAG where semantic judgment adds real value.**
   Offline ingestion/tagging, LM Wiki synthesis, hybrid semantic retrieval
   (PostgreSQL + `pgvector` + full-text search), rubric-based subjective
   grading, and personalized tutoring—all behind strict output schemas and
   cost/latency budgets.
4. **Separate media metadata from binary storage.** Persist only logical
   `asset_key`s and versions in the relational database. Serve course media
   through narrow S3-compatible storage ports (`AssetUploader`,
   `AssetUrlSigner`) backed by CDN edge caching and a client-side cache state
   machine.
5. **Start with PostgreSQL as the single operational datastore** (relational
   tables + `JSONB` + `pgvector` + full-text search) plus S3-compatible
   object storage, avoiding separate vector clusters or microservices until
   measured load requires them.

## Consequences

- **Positive:** Fast, predictable, and testable adaptive assessments; zero
  taxonomy drift between testing, tutoring, and course recommendations;
  minimal operational footprint during product exploration; trivial cloud
  storage migration (local MinIO ↔ Cloudflare R2 / S3 / OSS).
- **Trade-offs:** Requires discipline during content ingestion to map every
  question, wiki card, and lesson to canonical Knowledge Nodes, and requires
  an explicit evaluation harness for LLM rubrics and offline tagging quality.
