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

## Local assessment restart checks

The seeded multiple-choice demo uses process memory by default. For local
restart tests, explicitly supply a dedicated temporary SQLite file to each
app instance. Use only synthetic answers. The demo accepts caller-provided
learner IDs and has no account lifecycle, retention job or migration support.

```python
from pathlib import Path
from tempfile import TemporaryDirectory

from duvi_api.infrastructure.demo_progress import SQLiteDemoProgress
from duvi_api.interfaces.http.app import create_app

with TemporaryDirectory() as folder:
    path = Path(folder) / "demo.sqlite"
    first = create_app(demo_progress=SQLiteDemoProgress(path))
    restarted = create_app(demo_progress=SQLiteDemoProgress(path))
    # Run both TestClient sessions within this temporary directory's lifetime.
```

The app rejects this option outside development and test or when a student
identity verifier is configured. It never selects a file from environment
settings. The adapter takes a SQLite write transaction before checking the
learner and attempt ID. One row holds the submitted choice, original grading
outcome and resulting mastery snapshot. A retry returns the old snapshot
without changing the latest one. Changing a valid question or choice under
the same key returns 409. A retest requires a fresh ID. Lesson ranking and
media URL generation still run against the seeded catalog on each request.

Run `uv run --frozen pytest tests/integration/test_assessment_retry.py`
from `services/api` for restart, concurrency, conflict and rollback checks.
Use a fresh file if the fixture catalog or result format changes. PostgreSQL
score records, the Flutter quiz history and production configuration are
unchanged.

## Local setup

From the repository root:

```sh
docker compose -f infra/docker-compose.yml up -d --wait
cd services/api
uv sync --dev --locked
export DATABASE_URL=postgresql://duvi:duvi_dev_only@127.0.0.1:5432/duvi
uv run python -m duvi_api.infrastructure.migrations
```

Use the Compose-only MinIO credentials with `MinioAssets`. Compose MinIO
speaks HTTP on loopback, so the API on that machine sets `STORAGE_SECURE=false`
for `STORAGE_ENDPOINT`. Leave `STORAGE_PUBLIC_ENDPOINT` empty unless a phone
or browser must open `read_url`. The migration command is safe to rerun and rejects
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

## Paper presigned reads

Paper page bytes stay in a private bucket. The database stores only
`(asset_key, version)`. `read_url` is a short-lived SigV4 GET from
`MinioAssets.sign_read_url`. The signature covers the host, so the URL is
signed for the host the client will request and is never rewritten afterward.

`STORAGE_ENDPOINT` is the internal S3 API used for uploads, server-side reads,
and deletes (`host:port`, with `STORAGE_SECURE`). Compose MinIO listens on
`127.0.0.1:9000` without TLS, so the API process on that machine must set
`STORAGE_SECURE=false`. That flag does not turn off certificate checks. When
`STORAGE_PUBLIC_ENDPOINT` is unset, presigned URLs keep using this internal
endpoint, including its existing region lookup.

`STORAGE_PUBLIC_ENDPOINT` is optional. Set it when a phone or browser will
open `read_url`. It must be an `https://` URL whose host that device can
resolve: a DNS name, or a non-loopback address such as a LAN IP. Loopback
names (`localhost`, `127.0.0.1`, `::1`) are rejected because a phone cannot
reach the developer machine's loopback. A single-label Docker name such as
`minio` is also rejected. The signing client always uses HTTPS and the
default certificate check. It does not follow `STORAGE_SECURE`.

`STORAGE_REGION` (default `us-east-1`) is fixed on that signing client so
presign does not call the network to discover a bucket region. It is part of
the signature, so it must match the MinIO server region (`MINIO_REGION` when
set). It does not change the internal client.

Terminate TLS at a reverse proxy when phones need HTTPS. The proxy must
preserve the original `Host` header, which is the public endpoint host.
Replacing `Host` with the internal MinIO host makes MinIO reject the
signature. Forward to the private `STORAGE_ENDPOINT`. Do not enable anonymous
or public download on the bucket; a GET without the signature must fail.
Browser clients, including Flutter web, need bucket CORS that allows `GET`
and `HEAD` from the web app origin. Native phone apps are not subject to
CORS. A public bucket policy does not replace CORS or a valid signature.

Do not log `read_url`, `X-Amz-Signature`, storage access keys, storage secret
keys, or `Authorization` bearer tokens. The signature is a read credential.
