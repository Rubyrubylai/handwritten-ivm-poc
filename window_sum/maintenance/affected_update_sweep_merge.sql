-- same single-pass sweep as affected_update_sweep, but write back with one MERGE INTO:
-- an updated id is rewritten in place instead of DELETE + INSERT, and delete / adjust /
-- insert share one pass over mv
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

-- one source row per id: upsert (inserted / updated), delete, or adjust (affected)
MERGE INTO mv USING (
    SELECT id, account_id, ts, new_amount AS amount, new_sum AS window_sum, 'upsert' AS op
    FROM swept WHERE is_new
    UNION ALL
    SELECT id, NULL, NULL, NULL, NULL, 'delete'
    FROM changed_ids WHERE id NOT IN (SELECT id FROM swept WHERE is_new)
    UNION ALL
    SELECT id, NULL, NULL, NULL, new_sum, 'adjust'
    FROM swept
    WHERE is_mv AND new_sum <> old_sum AND id NOT IN (SELECT id FROM changed_ids)
) src ON mv.id = src.id
WHEN MATCHED AND src.op = 'delete' THEN DELETE
WHEN MATCHED AND src.op = 'adjust' THEN UPDATE SET window_sum = src.window_sum
WHEN MATCHED THEN UPDATE SET account_id = src.account_id, ts = src.ts, amount = src.amount, window_sum = src.window_sum
WHEN NOT MATCHED AND src.op = 'upsert' THEN
    INSERT (id, account_id, ts, amount, window_sum) VALUES (src.id, src.account_id, src.ts, src.amount, src.window_sum);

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
