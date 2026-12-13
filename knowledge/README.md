# LM Wiki & Seed Knowledge Corpus

Versioned concept cards for Duvi's LM Wiki / RAG layer live in PostgreSQL.
Every card anchors to a canonical Knowledge Node ID matching the question
bank and course catalog.

## Conventions

- Card bodies are concise Markdown structured for retrieval and learner
  remediation (core idea, worked example, common misconceptions).
- The original self-authored card is now a draft
  [database seed](../services/api/src/duvi_api/infrastructure/sql/0002_seed_concept_card.sql);
  the normal review flow is required before retrieval can serve it.
- Keep licensed content and student data out of this repository. See the
  [persistence contracts](../docs/api-persistence.md) for storage and setup.
