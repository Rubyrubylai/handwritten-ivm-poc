BEGIN TRANSACTION;

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;

-- calculate affected row's adjustments (where (ts, id) follows inserted row)
CREATE TEMP TABLE adjustments AS
SELECT m.id, SUM(d.w * (d.amount IS NOT NULL)::INT) AS adjustment
FROM mv m JOIN signed_delta d ON m.account_id = d.account_id AND (d.ts, d.id) <= (m.ts, m.id) -- find affected row
WHERE m.id NOT IN (SELECT id FROM changed_ids)
GROUP BY m.id HAVING SUM(d.w * (d.amount IS NOT NULL)::INT) <> 0;

-- calculate new row's value
CREATE TEMP TABLE new_rows AS
WITH added AS (
    -- inserted or updated rows
    SELECT id, account_id, ts, amount FROM signed_delta
    WHERE w > 0
), seeded AS (
    -- find previous window_count (faster than asof)
    SELECT a.*, COALESCE(o.window_count, 0) AS old_prefix
    FROM added a LEFT JOIN LATERAL (
        SELECT m.window_count FROM mv m
        WHERE m.account_id = a.account_id AND (m.ts, m.id) <= (a.ts, a.id)
        ORDER BY m.ts DESC, m.id DESC LIMIT 1
    ) o ON true
)
SELECT s.id, s.account_id, s.ts, s.amount,
       s.old_prefix + COALESCE(SUM(d.w * (d.amount IS NOT NULL)::INT), 0) AS window_count
FROM seeded s LEFT JOIN signed_delta d ON s.account_id = d.account_id AND (d.ts, d.id) <= (s.ts, s.id)
GROUP BY s.id, s.account_id, s.ts, s.amount, s.old_prefix;

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET window_count = mv.window_count + a.adjustment
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE changed_ids;
DROP TABLE signed_delta;
COMMIT;
