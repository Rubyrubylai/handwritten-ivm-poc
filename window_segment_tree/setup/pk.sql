SET VARIABLE frame_preceding = COALESCE(getvariable('frame_preceding'), 2);

CREATE TABLE tree_relation AS
SELECT id, ts, ROW_NUMBER() OVER (ORDER BY ts, id) AS pos -- pos is for knowing the frame
FROM transactions;

-- create treeId on tree_relation
CREATE TABLE tree_meta AS
SELECT COUNT(*) AS row_count,
       (1::BIGINT << CAST(CEIL(LOG2(GREATEST(COUNT(*), 1))) AS INTEGER)) AS leaf_base
FROM tree_relation;

ALTER TABLE tree_relation ADD COLUMN tree_id BIGINT;
UPDATE tree_relation SET tree_id = leaf_base + pos - 1 FROM tree_meta;
CREATE UNIQUE INDEX tree_relation_id ON tree_relation(id);
CREATE UNIQUE INDEX tree_relation_pos ON tree_relation(pos);

-- Heap numbering: root=1, children=2*i and 2*i+1, parent=i//2.
CREATE TABLE tree AS
WITH contributions AS (
    SELECT r.tree_id >> levels.level AS node_id,
           COALESCE(SUM(s.amount), 0) AS sum_value,
           COUNT(s.amount) AS non_null_count
    FROM tree_relation r
    JOIN transactions s ON s.id = r.id
    CROSS JOIN tree_meta m
    CROSS JOIN LATERAL range(CAST(LOG2(m.leaf_base) AS BIGINT) + 1) levels(level)
    GROUP BY node_id
)
SELECT nodes.node_id, COALESCE(c.sum_value, 0) AS sum_value,
       COALESCE(c.non_null_count, 0) AS non_null_count
FROM tree_meta m
CROSS JOIN LATERAL range(1, 2 * m.leaf_base) nodes(node_id)
LEFT JOIN contributions c USING (node_id);
CREATE UNIQUE INDEX tree_node_id ON tree(node_id);

-- MV and tree share the saved order, rather than independently choosing ties.
CREATE TABLE mv AS
SELECT s.id, s.account_id, s.ts, s.amount,
       SUM(s.amount) OVER (
           ORDER BY r.pos
           ROWS BETWEEN (getvariable('frame_preceding')) PRECEDING AND CURRENT ROW
       ) AS window_total
FROM transactions s JOIN tree_relation r ON s.id = r.id;
