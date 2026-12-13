INSERT INTO knowledge_nodes (id, title)
VALUES ('math.arithmetic.signed_numbers', 'Signed Numbers & Arithmetic Operations'),
       ('math.algebra.linear_equations', 'Single-Variable Linear Equations');

INSERT INTO knowledge_prerequisites (node_id, prerequisite_id)
VALUES ('math.algebra.linear_equations', 'math.arithmetic.signed_numbers');

WITH seed(body) AS (VALUES ($card$# Single-Variable Linear Equations

## Core Idea

A linear equation in one variable (`ax + b = c`, with `a != 0`) stays
balanced whenever the same arithmetic operation is applied to both sides.
Isolate the variable by undoing outer operations in reverse order.

## Worked Example

Solve `3(x - 2) = 12`:

1. Divide both sides by `3`: `x - 2 = 4`.
2. Add `2` to both sides: `x = 6`.
3. Verify in the original equation: `3(6 - 2) = 12`.

## Common Misconceptions

- Distributing only to the first term inside parentheses (`3(x - 2) -> 3x - 2`).
- Moving a term across the equals sign without flipping its sign.
$card$)
), edition AS (
    INSERT INTO content_versions (package, version, digest, payload)
    SELECT 'math-linear-equations', 1, encode(sha256(convert_to(body, 'UTF8')), 'hex'), body
    FROM seed
    RETURNING package, version, payload
)
INSERT INTO concept_cards (node_id, package, version, body)
SELECT 'math.algebra.linear_equations', package, version, payload FROM edition;
