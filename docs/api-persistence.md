# Phase-one persistence contracts

PostgreSQL is the source of truth for the new learning blocks. Use the narrow
ports in `duvi_api.domain.persistence`; the concrete adapters live in
`duvi_api.infrastructure`. Keep database drivers, grading keys, embeddings,
and object-store config out of client payloads.

| Contract | Identifier and behavior |
| --- | --- |
| Knowledge Node | Stable dot-separated ID. Prerequisite links use the same IDs. Concept cards are versioned by content edition; retrieval scopes cosine distance to one embedding model and dimension, or uses trigram matching. |
| Question bank | `(question_id, version)` points to a content edition, ordered node IDs and ordered figure references. Reads return only published questions. Rubrics add an independent version and stable criterion IDs. |
| Study Plan | `(learner_id, study_date, revision)`. Append revisions rather than overwriting; ordered tasks carry kind, covered nodes, minutes, and reason. The planner owns prerequisite feasibility. |
| Score Record | Append-only ID; raw/max points and awarded step points are exact decimals. Steps pin the question version, rubric version, and criterion ID. Persist scope and difficulty profile, never a Grade Band. |
| Content edition | `(package, version)` with an immutable digest/payload, review status, reviewer ID and publication time. The existing `ContentImporter` works with the PostgreSQL review adapter. Tier 1 reuses node/version; tier 2 reuses content hash/validation record. Only published versions are reusable; tier 3 stays in the existing learner-text TTL cache. |
| Asset reference | `(asset_key, version)` only. The MinIO adapter maps it to `v<version>/<asset_key>` in a private bucket, deletes superseded/expired versions, and produces short-lived read URLs. Provision the bucket before uploading. |
| Paper capture | `paper_id` scoped to `(owner_id, owner_enrollment_id)` with optimistic concurrency `version`, monotonic page asset versions, immutable `confirmed` state, retention expiry (`DUVI_PAPER_RETENTION_DAYS`), atomic cascade on profile deletion/expiry, and a durable `paper_object_purges` retry outbox (`0004_paper_captures.sql`). |

The phase-one wire DTOs are exported to
[`packages/contracts/persistence.schema.json`](../packages/contracts/persistence.schema.json).
These describe data, not endpoints. Existing demo assessment and authoring
console routes keep their current backends; new learning blocks should
compose the PostgreSQL adapters explicitly. Catalog writes stage records on a
draft edition; publishing remains a separate reviewed action.

## Local setup

From the repository root:

```sh
docker compose -f infra/docker-compose.yml up -d --wait
cd services/api
uv sync --dev --locked
export DATABASE_URL=postgresql://duvi:duvi_dev_only@127.0.0.1:5432/duvi
uv run python -m duvi_api.infrastructure.migrations
```

Use the Compose-only MinIO credentials with `MinioAssets` and
`secure=False` on loopback. The migration command is safe to rerun and rejects
edits to applied files. Add the next `NNNN_short_name.sql` to
`services/api/src/duvi_api/infrastructure/sql/` (for example,
`0003_capture.sql` after `0002_seed_concept_card.sql`). Each file must apply after
the preceding revision; the runner applies pending files in filename order
in one transaction and records their checksums. Never change or reorder an
applied revision. No external credentials, model calls, or licensed content
are needed.

To run the same storage integration tests as CI, point them at the local
Compose instance:

```sh
DUVI_TEST_DATABASE_URL="$DATABASE_URL" DUVI_TEST_MINIO_ENDPOINT=127.0.0.1:9000 uv run pytest
```

The tests create and remove an isolated database schema and private bucket.
If port 5432 is in use, start Compose with `DUVI_POSTGRES_PORT=55432` and
use the same port in the database URL. Regenerate both contract artifacts via
`uv run python ../../scripts/export_openapi.py` from `services/api`.
