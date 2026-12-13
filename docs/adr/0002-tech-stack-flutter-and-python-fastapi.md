# ADR-0002: Multi-Platform Flutter/Dart Client and Python FastAPI Modular Monolith

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

Duvi targets multiple client platforms (iOS, Android, iPad, Web, and desktop)
while rapidly iterating on AI-heavy backend workflows: adaptive testing
algorithms (Elo/BKT/IRT), hybrid RAG/LM Wiki retrieval over PostgreSQL +
`pgvector`, rubric-guided LLM grading, and offline evaluation pipelines.

We need a stack with high early velocity, strict static typing and automated
policy enforcement, clean state-machine ergonomics on both client and server,
and minimal operational overhead during product exploration.

## Decision

1. **Client (`apps/client/`): Flutter (Dart 3.5+)** with `flutter_riverpod`
   for narrow dependency injection, `go_router` for declarative routing, and
   strict Dart analyzer rules (`strict-casts`, `strict-inference`,
   `strict-raw-types`). Lifecycles are modeled with Dart 3 `sealed class`
   state machines and exhaustive `switch` expressions.
2. **Backend (`services/api/`): Python 3.13 + FastAPI + Pydantic v2**,
   managed with `uv` and enforced by `ruff` (format + lint), `pyright`
   (strict), and `pytest`. Organized as a Hexagonal modular monolith
   (`domain -> application -> infrastructure / interfaces`) with automated
   AST boundary tests rather than premature microservices.
3. **Wire contract (`packages/contracts/openapi.json`):** Exported directly
   from FastAPI and guarded by a policy test so client DTOs always track one
   canonical schema.
4. **Local infrastructure (`infra/docker-compose.yml`):** PostgreSQL 16 with
   `pgvector` plus MinIO (S3-compatible object storage).

## Consequences

- **Positive:** Single client codebase across mobile, tablet, web, and
  desktop; native Python ecosystem for LLM orchestration, RAG, evals, and
  adaptive math; strict type/boundary checks on both sides from day one.
- **Trade-offs:** Cross-language boundary between Dart and Python requires
  keeping `packages/contracts/openapi.json` synchronized (enforced by CI).
  Native Flutter runner folders (`ios/`, `android/`, `macos/`, `web/`) are
  generated locally via `flutter create .` once the Flutter SDK is installed.
