# Phase-One Original Content Packs

Original, self-authored Simplified Chinese senior-high mathematics content packs
formatted for Duvi's content console importer (`POST /content/packages`).

## Provenance and boundary

- Every question, worked solution, step-level scoring rubric, error cause,
  solution model, lesson note, and SVG diagram in this directory is original
  to Duvi and explicitly labeled as illustrative (not official marking).
- No licensed exam papers, official marking schemes, or learner submissions
  are committed here.

## Packs and prerequisite closure

The six JSON packs form a 20-node prerequisite-closed directed acyclic graph
aligned with the Phase-One demo closure (inner angle bisector, plane vectors,
sequences) and PEP-A 2019 chapters 1 through 10:

- `phase1-foundations-algebra.json` (Ch 1-3: sets, inequalities, functions)
- `phase1-triangle-geometry-trigonometry.json` (triangle similarity, angle
  bisector theorem, law of sines and cosines)
- `phase1-plane-vectors.json` (Ch 6: linear operations, coordinates, dot
  product and unit-vector angle bisector)
- `phase1-sequences.json` (arithmetic sequences, geometric sequences, summation
  methods)
- `phase1-exponential-logarithmic-trig.json` (Ch 4-5: exponents/logarithms,
  arbitrary angles/radians, trig identities and sinusoidal graphs)
- `phase1-complex-solids-and-probability.json` (Ch 7-10: complex numbers,
  prisms/pyramids, parallel/perpendicular lines and planes, descriptive
  statistics and histograms, stratified sampling and classical probability)

Vector diagrams live under `assets/phase1/figures/` and are referenced by
logical `asset_key` and integer `version` (`1`).

## Validation

Run `./scripts/verify.sh` from the repository root. The integration test suite
(`services/api/tests/integration/test_phase1_content_packs.py`) validates every
pack through the content console HTTP importer, review lifecycle, reuse tiers,
prerequisite closure, error-tag alignment, diagram asset existence, and
server-side MathML rendering.
