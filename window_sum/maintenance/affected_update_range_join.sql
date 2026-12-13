-- for rows whose values have not changed directly
BEGIN TRANSACTION;

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;
-- group by partition key (account) and order key (id)
CREATE TEMP TABLE delta_amounts AS
SELECT account, id, SUM(w * amount) AS change
FROM signed_delta GROUP BY account, id
HAVING SUM(w * amount) <> 0;

-- calculate affected row's adjustments
CREATE TEMP TABLE adjustments AS
SELECT m.id, SUM(d.change) AS adjustment
FROM mv m JOIN delta_amounts d ON m.account = d.account AND d.id <= m.id -- find affected row
WHERE m.id NOT IN (SELECT id FROM changed_ids)
GROUP BY m.id HAVING SUM(d.change) <> 0;

-- calculate new row's value
CREATE TEMP TABLE new_rows AS
WITH added AS (
    SELECT * FROM sales WHERE id IN (SELECT id FROM changed_ids)
), seeded AS (
    -- find previous (faster than asof)
    SELECT a.*, COALESCE(o.window_sum, 0) AS old_prefix
    FROM added a LEFT JOIN LATERAL (
        SELECT m.window_sum FROM mv m
        WHERE m.account = a.account AND m.id <= a.id
        ORDER BY m.id DESC LIMIT 1
    ) o ON true
)
SELECT s.id, s.account, s.amount,
       s.old_prefix + COALESCE(SUM(d.change), 0) AS window_sum
FROM seeded s LEFT JOIN delta_amounts d ON s.account = d.account AND d.id <= s.id
GROUP BY s.id, s.account, s.amount, s.old_prefix;

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET window_sum = mv.window_sum + a.adjustment
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE delta_amounts;
DROP TABLE changed_ids;
DROP TABLE signed_delta;
COMMIT;
