BEGIN TRANSACTION;

-- Consolidate the old -1 / new +1 rows before touching any ancestors.
CREATE TEMP TABLE leaf_changes AS
SELECT r.id, r.pos, r.tree_id,
       SUM(COALESCE(d.amount, 0) * d.w) AS sum_delta,
       SUM(CASE WHEN d.amount IS NULL THEN 0 ELSE d.w END) AS count_delta
FROM signed_delta d JOIN tree_relation r ON r.id = d.id
GROUP BY r.id, r.pos, r.tree_id;

CREATE TEMP TABLE node_changes AS
WITH RECURSIVE ancestors(node_id, sum_delta, count_delta) AS (
    SELECT tree_id, sum_delta, count_delta FROM leaf_changes
    UNION ALL
    SELECT node_id // 2, sum_delta, count_delta FROM ancestors WHERE node_id > 1
)
SELECT node_id, SUM(sum_delta) AS sum_delta, SUM(count_delta) AS count_delta
FROM ancestors GROUP BY node_id;

UPDATE tree AS t
SET sum_value = t.sum_value + c.sum_delta,
    non_null_count = t.non_null_count + c.count_delta
FROM node_changes c WHERE t.node_id = c.node_id;

-- A change at p affects outputs p..p+frame_preceding (clipped at the end).
CREATE TEMP TABLE affected_positions AS
SELECT DISTINCT positions.pos
FROM leaf_changes c CROSS JOIN tree_meta m
CROSS JOIN LATERAL range(
    c.pos, LEAST(m.row_count, c.pos + getvariable('frame_preceding')) + 1
) positions(pos);

-- Decompose each inclusive frame into disjoint tree nodes.
-- Odd left boundary: consume the left node; even right: consume the right node.
-- Then advance the remaining boundaries to their parents.
CREATE TEMP TABLE frame_nodes AS
WITH RECURSIVE boundaries(pos, left_node, right_node) AS (
    SELECT a.pos,
           m.leaf_base + GREATEST(1, a.pos - getvariable('frame_preceding')) - 1,
           m.leaf_base + a.pos - 1
    FROM affected_positions a CROSS JOIN tree_meta m
    UNION ALL
    SELECT pos, (left_node + 1) // 2, (right_node - 1) // 2
    FROM boundaries
    WHERE (left_node + 1) // 2 <= (right_node - 1) // 2
)
SELECT pos, picked.node_id
FROM boundaries
CROSS JOIN LATERAL UNNEST([
    CASE WHEN left_node % 2 = 1 THEN left_node END,
    CASE WHEN right_node % 2 = 0 THEN right_node END
]) picked(node_id)
WHERE picked.node_id IS NOT NULL;

CREATE TEMP TABLE new_totals AS
SELECT f.pos,
       CASE WHEN SUM(t.non_null_count) = 0 THEN NULL ELSE SUM(t.sum_value) END AS window_total
FROM frame_nodes f JOIN tree t ON t.node_id = f.node_id
GROUP BY f.pos;

-- Update projected amount too; only amount-update identities are supported.
UPDATE mv AS m SET amount = s.amount, window_total = n.window_total
FROM new_totals n
JOIN tree_relation r ON r.pos = n.pos
JOIN transactions s ON s.id = r.id
WHERE m.id = r.id;

DROP TABLE new_totals;
DROP TABLE frame_nodes;
DROP TABLE affected_positions;
DROP TABLE node_changes;
DROP TABLE leaf_changes;
DROP TABLE signed_delta;
COMMIT;
