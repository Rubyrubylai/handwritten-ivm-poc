-- merge the old MV rows and the delta into one stream ordered by timestamp, and get every
-- adjustment and every new row's value from a single window pass (no ASOF / range join):
--   new window_sum = old window_sum at this position + sum of changes up to this timestamp
BEGIN TRANSACTION;

-- Rebuild touched accounts with tied timestamps or NULL amounts.
CREATE TEMP TABLE rebuild_accounts AS SELECT * FROM sum_rebuild_accounts;

DELETE FROM signed_delta WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;

-- one row per (account_id, id) touched by the delta (id is unique, so at most one w > 0 row)
CREATE TEMP TABLE delta_groups AS
SELECT account_id, ts, id,
       SUM(w * amount) AS change,
       ANY_VALUE(amount) FILTER (WHERE w > 0) AS new_amount,
       BOOL_OR(w > 0) AS is_new
FROM signed_delta GROUP BY account_id, ts, id;

-- (account_id, from_ts, seed): rows before from_ts are untouched
CREATE TEMP TABLE starts AS
SELECT s.account_id, s.from_ts, COALESCE(m.window_sum, 0) AS seed
FROM (SELECT account_id, MIN(ts) AS from_ts FROM delta_groups GROUP BY account_id) s
ASOF LEFT JOIN mv m ON s.account_id = m.account_id AND m.ts < s.from_ts; -- find prev

-- Combine the old prefix and its delta into one row per timestamp before
-- the ROWS sweep. A replacement can have a different id at the same timestamp.
CREATE TEMP TABLE swept AS
WITH stream AS (
    SELECT m.account_id, m.ts, m.id, m.window_sum AS old_sum, 0 AS change,
           NULL::BIGINT AS new_amount, FALSE AS is_new, TRUE AS is_mv -- old row
    FROM mv m JOIN starts s ON m.account_id = s.account_id AND m.ts >= s.from_ts
    UNION ALL
    SELECT account_id, ts, id, NULL, change, new_amount, is_new, FALSE -- delta
    FROM delta_groups
), positions AS (
    SELECT account_id, ts, COALESCE(MAX(id) FILTER (WHERE is_new), MAX(id)) AS id,
           BOOL_OR(is_mv) AS is_mv, BOOL_OR(is_new) AS is_new,
           MAX(new_amount) AS new_amount, MAX(old_sum) AS old_sum, SUM(change) AS change
    FROM stream GROUP BY account_id, ts
)
SELECT x.account_id, x.ts, x.id, x.is_mv, x.is_new, x.new_amount, x.old_sum,
       COALESCE(LAST_VALUE(x.old_sum IGNORE NULLS) OVER w, s.seed)
     + SUM(x.change) OVER w AS new_sum
FROM positions x JOIN starts s USING (account_id)
WINDOW w AS (
    PARTITION BY x.account_id ORDER BY x.ts
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
);

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);

-- update affected row (only whose value has changed)
UPDATE mv SET window_sum = f.new_sum
FROM swept f
WHERE f.is_mv AND mv.id = f.id AND f.new_sum <> f.old_sum;

-- insert new row
INSERT INTO mv SELECT id, account_id, ts, new_amount, new_sum FROM swept WHERE is_new;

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

DROP TABLE swept;
DROP TABLE starts;
DROP TABLE delta_groups;
DROP TABLE changed_ids;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
