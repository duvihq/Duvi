# Curriculum review queue benchmark

The authenticated `GET /content/packages` endpoint lists every edition.
On main each refresh ran one SELECT, extracted a title from each payload
(268,092 or 13,405,152 bytes in total) and sorted versions in a temporary
B-tree. The candidate still runs one SELECT. SQLite reads the ordered
summary index without JSON function or sort instructions. Writes maintain
the index in the same transaction. No separate cache or invalidation is needed.

## Reproduce on Linux

Use the candidate checkout and a clean main checkout at
`593b78791284e090ab765419baad0099a8b15cf3`. Set `BASE` to the absolute root of
that main checkout and run the following from the candidate root.

```sh
cd services/api
uv sync --frozen --dev
export PYTHONHASHSEED=0 PYTHONDONTWRITEBYTECODE=1
for size in 12 600
do
  for src in "$BASE/services/api/src" "$PWD/src" "$PWD/src" "$BASE/services/api/src"
  do
    echo "$size editions using $src"
    PYTHONPATH="$src" .venv/bin/python benchmarks/review_queue.py "$size" --repeats 40
  done
done
```

Each fresh process uses the same six bundled math packs, increasing version
numbers, five review states and fixed decision timestamps in a temporary
database. TestClient sends sequential requests with a temporary curriculum
identity. A missing token must return 401. Every timed response must match
the first successful body byte for byte. Compare the reported hashes across
checkouts.

- Warm HTTP reuses a primed app. First HTTP times the first authorized GET
  on a fresh app and client with an initialized database. Both include
  authentication and serialization. Neither includes process start, network,
  browser rendering or forced OS cache eviction.
- Store read includes opening the connection and creating domain objects.
  Register includes digest and commit after fixture construction. Decision
  includes the transition, history insert and commit.
- Open unindexed times store initialization after dropping the index if
  present. It isolates the one-time upgrade cost on a populated database
  with warm filesystem caches. The drop and result checks are outside the
  timer. Database bytes are measured before this experiment. Peak RSS
  covers the entire process including seeding.

## Measurements

Linux, Python 3.13.5, SQLite 3.46.1, shared host. Cells show **p50 ms /
p95 ms / operations per second**. Each column is a separate run in execution
order. The median and nearest-rank p95 use wall time. Throughput divides the
operation count by summed timed duration.

### 12 editions

| Operation (samples per run) | Main 1 | Candidate 1 | Candidate 2 | Main 2 |
| --- | ---: | ---: | ---: | ---: |
| Warm HTTP (40) | 5.725 / 11.592 / 147.50 | 5.659 / 11.965 / 147.17 | 4.241 / 9.440 / 204.01 | 2.779 / 3.675 / 357.25 |
| First HTTP (40) | 23.470 / 37.117 / 34.72 | 22.965 / 36.884 / 40.48 | 20.517 / 33.649 / 38.17 | 17.186 / 60.687 / 41.46 |
| Store read (40) | 1.017 / 1.596 / 917.09 | 0.384 / 1.007 / 1860.34 | 0.418 / 0.697 / 2197.61 | 0.724 / 3.614 / 915.78 |
| Register (12) | 0.738 / 2.153 / 1158.85 | 0.828 / 2.960 / 930.51 | 0.566 / 0.952 / 1618.78 | 0.592 / 1.044 / 1476.50 |
| Decision (21) | 0.373 / 0.606 / 2479.98 | 0.478 / 0.618 / 1974.38 | 0.375 / 0.482 / 2553.84 | 0.374 / 0.553 / 2441.06 |
| Open unindexed (40) | 0.284 / 0.347 / 3710.31 | 0.759 / 1.126 / 1166.86 | 0.841 / 1.007 / 1182.74 | 0.205 / 0.295 / 3919.01 |
| Peak RSS (KiB) | 69856 | 69180 | 69412 | 69000 |
| Database (bytes) | 770048 | 774144 | 774144 | 770048 |

All four responses matched SHA-256 `b83ff7354a9347c65716eb17a8e0807c4657ce626b82be85bcbc00e2ec18b971` for this size.

### 600 editions

| Operation (samples per run) | Main 1 | Candidate 1 | Candidate 2 | Main 2 |
| --- | ---: | ---: | ---: | ---: |
| Warm HTTP (40) | 20.666 / 25.930 / 46.58 | 10.089 / 23.281 / 81.01 | 7.706 / 18.317 / 102.92 | 25.412 / 30.808 / 39.36 |
| First HTTP (40) | 42.534 / 99.446 / 16.99 | 30.367 / 55.650 / 27.61 | 32.331 / 87.974 / 25.75 | 53.896 / 107.163 / 16.12 |
| Store read (40) | 18.266 / 40.252 / 31.39 | 2.779 / 4.209 / 255.63 | 2.815 / 4.701 / 307.46 | 22.957 / 35.083 / 41.80 |
| Register (600) | 0.793 / 2.276 / 925.43 | 0.891 / 1.467 / 687.02 | 0.901 / 1.501 / 938.13 | 0.815 / 1.481 / 1033.83 |
| Decision (1200) | 0.406 / 0.883 / 1916.42 | 0.504 / 0.719 / 1789.62 | 0.486 / 0.674 / 1959.52 | 0.414 / 0.688 / 1953.22 |
| Open unindexed (40) | 0.236 / 0.727 / 3095.08 | 20.198 / 31.193 / 46.56 | 21.129 / 72.258 / 39.71 | 0.221 / 0.380 / 4071.55 |
| Peak RSS (KiB) | 72156 | 72448 | 71648 | 72980 |
| Database (bytes) | 35508224 | 35684352 | 35684352 | 35508224 |

All four responses matched SHA-256 `209947e361398e8ddf98e458825c56295aea030607272d359c10589f3581ddf9` for this size.

The large queue's warm median improved by 2.05× and 3.30× across the two
pairs. The store medians improved by 6.57× and 8.16×. The small queue shows
no reliable end-to-end gain. At 600 editions the index adds 176,128 bytes,
about 20–21 ms to the median first open, 0.086–0.098 ms to median registration
and 0.072–0.098 ms to median decisions. Host load varied between runs.
Treat these measurements as local evidence for repeated queue reads. The
response size and number of rendered rows still scale with edition count.

## Integration checks

Run `uv run --frozen pytest tests/integration/test_review_queue.py` from
`services/api`. The negative control drops the index to expose the JSON work.
The tests reopen populated databases, check exact summaries after transitions,
reject unauthorized readers and keep unrelated details readable if a legacy
row is damaged. For rollback, the previous code can read the same tables.
Dropping `editions_review_queue` after reverting the application removes the
additional write overhead.
