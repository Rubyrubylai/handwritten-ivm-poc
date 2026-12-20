-- precompute cumulative deltas so each MV row can look up its adjustment
BEGIN TRANSACTION;

-- Rebuild touched accounts with tied timestamps or NULL amounts.
CREATE TEMP TABLE rebuild_accounts AS SELECT * FROM sum_rebuild_accounts;

DELETE FROM signed_delta WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;
-- group signed deltas by partition key (account_id) and ordering key (ts)
CREATE TEMP TABLE delta_amounts AS
SELECT account_id, ts, SUM(w * amount) AS change
FROM signed_delta GROUP BY account_id, ts
HAVING SUM(w * amount) <> 0;

CREATE TEMP TABLE delta_prefix AS
SELECT account_id, ts,
       SUM(change) OVER (
           PARTITION BY account_id ORDER BY ts
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS adjustment
FROM delta_amounts;

-- since the MV stores cumulative sums, each delta affects its own row and all following rows in the same account_id
-- for rows whose values have not changed directly
CREATE TEMP TABLE adjustments AS
SELECT m.id, d.adjustment
FROM (SELECT * FROM mv WHERE account_id IN (SELECT account_id FROM delta_prefix)) m -- only accounts in the delta
ASOF JOIN delta_prefix d
    ON m.account_id = d.account_id AND d.ts <= m.ts
WHERE m.id NOT IN (SELECT id FROM changed_ids) AND d.adjustment <> 0;

-- all previous rows in the same account_id need to be accumulated
CREATE TEMP TABLE new_rows AS
WITH added AS (
    -- inserted or updated rows (deleted ids have no w > 0 row)
    SELECT id, account_id, ts, amount FROM signed_delta
    WHERE w > 0 AND account_id NOT IN (SELECT account_id FROM rebuild_accounts)
)
SELECT s.id, s.account_id, s.ts, s.amount,
       COALESCE(o.window_sum, 0) + COALESCE(d.adjustment, 0) AS window_sum
FROM added s
ASOF LEFT JOIN (SELECT * FROM mv WHERE account_id IN (SELECT account_id FROM signed_delta)) o -- only accounts in the delta
    ON s.account_id = o.account_id AND o.ts <= s.ts -- old accumulated data
ASOF LEFT JOIN delta_prefix d ON s.account_id = d.account_id AND d.ts <= s.ts; -- accumulated delta
DROP TABLE delta_prefix;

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
