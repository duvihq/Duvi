# ADR-0004: Versioned Chinese LM Wiki and Hybrid Retrieval

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

PRD section 10.5 and OD-4 through OD-6 call for Chinese exact-term retrieval,
a Chinese golden evaluation, and migrating the Markdown wiki while only
one card exists. Licensed content cannot be stored in the public repository.

## Decision

- **OD-4:** Use PostgreSQL trigram word similarity in three channels: title,
  aliases, and body, in decreasing priority. A literal substring match
  also qualifies, so short terms can match inside continuous Chinese text.
  Index all three channels using GIN. Do not introduce a tokenizer extension
  or assume PostgreSQL full-text stemming works for Chinese.
- **OD-5:** Use local BGE-M3 dense embeddings and exact cosine-distance
  recall via pgvector. Fuse the trigram and vector rankings using reciprocal
  rank fusion with deterministic slug tie-breaking. Compare both branches
  and the fusion on the [Chinese golden set](../../evals/README.md).
- **OD-6:** Import sanitized JSON fixtures into immutable PostgreSQL versions.
  Only the latest version per slug is searchable. Keep versioned embeddings
  per model and use canonical node IDs without depending on another block's
  tables or foreign keys.

## Consequences

The seed-sized corpus does not need an approximate vector index; re-evaluate
with measured corpus size and latency. Tokenization, model tuning, and wider
curriculum acceptance require a larger independent Chinese benchmark. The
CLI and use cases can serve future consumers without changing public API
routes or the OpenAPI contract in this block.
