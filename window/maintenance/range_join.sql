-- for rows whose values have not changed directly
BEGIN TRANSACTION;

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;
-- group signed deltas by partition key (account) and ordering key (id)
CREATE TEMP TABLE delta_amounts AS
SELECT account, id, SUM(w * amount) AS change
FROM signed_delta GROUP BY account, id
HAVING SUM(w * amount) <> 0;

CREATE TEMP TABLE adjustments AS
SELECT m.id, SUM(d.change) AS adjustment
FROM mv m JOIN delta_amounts d ON m.account = d.account AND d.id <= m.id
WHERE m.id NOT IN (SELECT id FROM changed_ids)
GROUP BY m.id HAVING SUM(d.change) <> 0;

CREATE TEMP TABLE new_rows AS
WITH added AS (
    SELECT * FROM sales WHERE id IN (SELECT id FROM changed_ids)
), seeded AS (
    SELECT s.*, COALESCE(o.running_total, 0) AS old_prefix
    FROM added s LEFT JOIN LATERAL (
        SELECT m.running_total FROM mv m
        WHERE m.account = s.account AND m.id <= s.id
        ORDER BY m.id DESC LIMIT 1
    ) o ON true
)
SELECT s.id, s.account, s.amount,
       s.old_prefix + COALESCE(SUM(d.change), 0) AS running_total
FROM seeded s LEFT JOIN delta_amounts d ON s.account = d.account AND d.id <= s.id
GROUP BY s.id, s.account, s.amount, s.old_prefix;

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET running_total = mv.running_total + a.adjustment
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE delta_amounts;
DROP TABLE changed_ids;
DROP TABLE signed_delta;
COMMIT;
