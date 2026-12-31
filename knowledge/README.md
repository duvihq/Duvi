# LM Wiki & Seed Knowledge Corpus

Versioned concept cards for Duvi's LM Wiki / RAG layer live in PostgreSQL.
Every card anchors to a canonical Knowledge Node ID matching the question
bank and course catalog.

The original English card is a draft
[database seed](../services/api/src/duvi_api/infrastructure/sql/0002_seed_concept_card.sql)
in the reviewed [persistence store](../docs/api-persistence.md). That store
only serves published cards. The independent Chinese seed index below is
used by the local retrieval CLI and recall evaluation; it is not connected
to the publication workflow or exposed through the API.

## Corpus and versions

- [The simplified Chinese seed](wiki/zh-cn.seed.json) is a self-authored
  fixture, including the original linear-equations card translated with the
  same slug, node, prerequisite, difficulty band, and worked example.
- A JSON card contains `slug`, a positive integer `version`, `knowledge_node_id`,
  `prerequisites`, `difficulty_band`, `title`, `aliases`, and a Markdown
  `body`, structured for retrieval and remediation. Store formulas as LaTeX
  source. Keep licensed content and student data out of the repository.
- The importer applies schema migrations before writing cards and embeddings
  in one import transaction. An identical re-import leaves existing rows
  intact; changes require a higher version. Old versions are retained, but
  only the latest version of each slug is searchable. Embeddings are keyed
  by model as well as card version.

## Run locally

From the repository root, start `docker compose -f infra/docker-compose.yml
up -d postgres` and export `DUVI_WIKI_DATABASE_URL` for that database.
The migration role must be allowed to install extensions if they are not
already installed. Set up an isolated Python environment for the optional
CPU model runtime; regular backend installs and CI do not need it.

```sh
uv venv --python 3.13 .local/wiki-venv
uv pip install --python .local/wiki-venv/bin/python --torch-backend cpu \
  -e services/api 'torch>=2.6,<3' 'transformers>=4.50,<5'

model_revision=5617a9f61b028005a4858fdac845db406aefb181
mkdir -p .local/bge-m3
for file in config.json tokenizer.json tokenizer_config.json \
  sentencepiece.bpe.model special_tokens_map.json pytorch_model.bin; do
  curl -fL "https://huggingface.co/BAAI/bge-m3/resolve/${model_revision}/${file}" \
    -o ".local/bge-m3/${file}" || break
done

.local/wiki-venv/bin/python -m duvi_api.interfaces.wiki_cli \
  --model-path .local/bge-m3 ingest knowledge/wiki/zh-cn.seed.json
.local/wiki-venv/bin/python -m duvi_api.interfaces.wiki_cli \
  --model-path .local/bge-m3 search "$WIKI_QUERY"
```

The model weights are about 2.2 GB. Keep only the six downloaded files in
the model directory; the adapter verifies their SHA-256 hashes before
loading. Ingestion and queries use local files and do not make
model-provider requests. See [recall evaluation](../evals/README.md).

## Offline concept cards

The Flutter concept library uses the ten versioned identities, aliases and
prerequisite edges from the Chinese seed. The client lesson text, examples
and practice choices are separately authored for a short offline review.
A hermetic fixture check compares the identity graph with the seed and
exercises the local search against the repository recall cases. Update both
catalogs deliberately when a seed identity, version or prerequisite changes.

The local search ranks identifiers, titles, aliases, explanations and
shared character pairs. A related result shows the overlapping text.
It performs no embedding, server lookup, query persistence or publication.
A self-check has no effect on formal scores, planner time or rewards.
