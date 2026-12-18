-- recompute the running sum only from the first changed timestamp of each account_id
-- (same idea as window_max/affected_rebuild): no join with the delta per row,
-- one window sort over the suffix, seeded by the old window_sum just before it
BEGIN TRANSACTION;

-- Rebuild touched accounts with tied timestamps or NULL amounts.
CREATE TEMP TABLE rebuild_accounts AS SELECT * FROM sum_rebuild_accounts;

DELETE FROM signed_delta WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;

-- (account_id, from_ts, seed): where the recompute starts and the old running sum before it
-- rows before from_ts are untouched, so their old window_sum is still correct
CREATE TEMP TABLE starts AS
SELECT s.account_id, s.from_ts, COALESCE(m.window_sum, 0) AS seed
FROM (SELECT account_id, MIN(ts) AS from_ts FROM signed_delta GROUP BY account_id) s
ASOF LEFT JOIN mv m ON s.account_id = m.account_id AND m.ts < s.from_ts; -- find prev

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);

-- suffix = kept old rows at or after from_ts + inserted / updated rows
CREATE TEMP TABLE fix AS
WITH suffix AS (
    SELECT m.id, m.account_id, m.ts, m.amount, m.window_sum AS old_sum, FALSE AS is_new -- affected row
    FROM mv m JOIN starts s ON m.account_id = s.account_id AND m.ts >= s.from_ts
    UNION ALL
    SELECT id, account_id, ts, amount, NULL, TRUE -- inserted or updated row
    FROM signed_delta WHERE w > 0
)
SELECT x.id, x.account_id, x.ts, x.amount, x.old_sum, x.is_new,
       s.seed + SUM(x.amount) OVER (
           PARTITION BY x.account_id ORDER BY x.ts
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS new_sum
FROM suffix x JOIN starts s USING (account_id);

-- update affected row (only whose value has changed)
UPDATE mv SET window_sum = f.new_sum
FROM fix f
WHERE NOT f.is_new AND mv.id = f.id AND f.new_sum <> f.old_sum;

-- insert new row
INSERT INTO mv SELECT id, account_id, ts, amount, new_sum FROM fix WHERE is_new;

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

DROP TABLE fix;
DROP TABLE starts;
DROP TABLE changed_ids;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
