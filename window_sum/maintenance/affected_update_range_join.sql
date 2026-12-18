-- for rows whose values have not changed directly
BEGIN TRANSACTION;

-- Rebuild touched accounts with tied timestamps or NULL amounts.
CREATE TEMP TABLE rebuild_accounts AS SELECT * FROM sum_rebuild_accounts;

DELETE FROM signed_delta WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;
-- calculate each row's total change
CREATE TEMP TABLE delta_amounts AS
SELECT account_id, ts, SUM(w * amount) AS change
FROM signed_delta GROUP BY account_id, ts
HAVING SUM(w * amount) <> 0;

-- calculate affected row's adjustments (where ts >= changed ts)
CREATE TEMP TABLE adjustments AS
SELECT m.id, SUM(d.change) AS adjustment
FROM mv m JOIN delta_amounts d ON m.account_id = d.account_id AND d.ts <= m.ts -- find affected row
WHERE m.id NOT IN (SELECT id FROM changed_ids)
GROUP BY m.id HAVING SUM(d.change) <> 0;

-- calculate new row's value
CREATE TEMP TABLE new_rows AS
WITH added AS (
    -- inserted or updated rows
    SELECT id, account_id, ts, amount FROM signed_delta
    WHERE w > 0 AND account_id NOT IN (SELECT account_id FROM rebuild_accounts)
), seeded AS (
    -- find previous window_sum (faster than asof)
    SELECT a.*, COALESCE(o.window_sum, 0) AS old_prefix
    FROM added a LEFT JOIN LATERAL (
        SELECT m.window_sum FROM mv m
        WHERE m.account_id = a.account_id AND m.ts <= a.ts
        ORDER BY m.ts DESC LIMIT 1
    ) o ON true
)
SELECT s.id, s.account_id, s.ts, s.amount,
       s.old_prefix + COALESCE(SUM(d.change), 0) AS window_sum
FROM seeded s LEFT JOIN delta_amounts d ON s.account_id = d.account_id AND d.ts <= s.ts
GROUP BY s.id, s.account_id, s.ts, s.amount, s.old_prefix;

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET window_sum = mv.window_sum + a.adjustment
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

-- Recompute the fallback partitions.
DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);
INSERT INTO mv
SELECT id, account_id, ts, amount,
       SUM(amount) OVER (
           PARTITION BY account_id ORDER BY ts
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_sum
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE delta_amounts;
DROP TABLE changed_ids;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
