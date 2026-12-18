BEGIN TRANSACTION;

-- AVG = SUM / COUNT, running sum and count kept in openivm_mv
-- a delta row changes the running sum and count of itself and every row after it

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;

-- change of sum and count per (account_id, ts, id); NULL amounts change nothing
CREATE TEMP TABLE delta_changes AS
SELECT account_id, ts, id,
       COALESCE(SUM(w * amount), 0) AS sum_change,
       SUM(w * (amount IS NOT NULL)::INT) AS count_change
FROM signed_delta
GROUP BY account_id, ts, id
HAVING COALESCE(SUM(w * amount), 0) <> 0 OR SUM(w * (amount IS NOT NULL)::INT) <> 0;

-- calculate total delta changes
CREATE TEMP TABLE delta_prefix AS
SELECT account_id, ts, id,
       SUM(sum_change) OVER w AS sum_adjustment,
       SUM(count_change) OVER w AS count_adjustment
FROM delta_changes
WINDOW w AS (
    PARTITION BY account_id ORDER BY ts, id
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
);

-- affected rows (not changed themselves): add the changes before it
CREATE TEMP TABLE adjustments AS
SELECT o.id,
       o.run_sum + d.sum_adjustment AS run_sum,
       o.run_count + d.count_adjustment AS run_count
FROM (SELECT * FROM openivm_mv WHERE account_id IN (SELECT account_id FROM delta_prefix)) o
ASOF JOIN delta_prefix d ON o.account_id = d.account_id AND (d.ts, d.id) <= (o.ts, o.id)
WHERE o.id NOT IN (SELECT id FROM changed_ids)
  AND (d.sum_adjustment <> 0 OR d.count_adjustment <> 0);

-- inserted or updated rows: old running state at this position + changes up to it
CREATE TEMP TABLE new_rows AS
WITH added AS (
    -- inserted or updated rows
    SELECT id, account_id, ts, amount FROM signed_delta
    WHERE w > 0
), seeded AS (
    -- old running state at this position (own old version included; faster than asof)
    SELECT a.*,
           COALESCE(o.run_sum, 0) AS old_sum,
           COALESCE(o.run_count, 0) AS old_count
    FROM added a LEFT JOIN LATERAL (
        SELECT m.run_sum, m.run_count FROM openivm_mv m
        WHERE m.account_id = a.account_id AND (m.ts, m.id) <= (a.ts, a.id)
        ORDER BY m.ts DESC, m.id DESC LIMIT 1
    ) o ON true
)
-- add all changes up to this id
SELECT s.id, s.account_id, s.ts, s.amount,
       s.old_sum + COALESCE(SUM(d.sum_change), 0) AS run_sum,
       s.old_count + COALESCE(SUM(d.count_change), 0) AS run_count
FROM seeded s LEFT JOIN delta_changes d ON s.account_id = d.account_id AND (d.ts, d.id) <= (s.ts, s.id)
GROUP BY s.id, s.account_id, s.ts, s.amount, s.old_sum, s.old_count;

-- TODO: asof is slower, need to check
-- CREATE TEMP TABLE new_rows AS
-- SELECT i.id, i.account_id, i.ts, i.amount,
--        COALESCE(o.run_sum, 0) + COALESCE(d.sum_adjustment, 0) AS run_sum,
--        COALESCE(o.run_count, 0) + COALESCE(d.count_adjustment, 0) AS run_count
-- FROM (SELECT id, account_id, ts, amount FROM signed_delta WHERE w > 0) i
-- ASOF LEFT JOIN openivm_mv o ON i.account_id = o.account_id AND (o.ts, o.id) <= (i.ts, i.id) -- old state (own old version included)
-- ASOF LEFT JOIN delta_prefix d ON i.account_id = d.account_id AND (d.ts, d.id) <= (i.ts, i.id); -- changes up to it

-- write back to mv and openivm_mv
DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
DELETE FROM openivm_mv WHERE id IN (SELECT id FROM changed_ids);

UPDATE mv SET window_avg = a.run_sum / NULLIF(a.run_count, 0) -- 0 / NULL = NULL
FROM adjustments a WHERE mv.id = a.id;
UPDATE openivm_mv SET run_sum = a.run_sum, run_count = a.run_count
FROM adjustments a WHERE openivm_mv.id = a.id;

INSERT INTO mv
SELECT id, account_id, ts, amount, run_sum / NULLIF(run_count, 0) FROM new_rows;
INSERT INTO openivm_mv
SELECT id, account_id, ts, run_sum, run_count FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE delta_prefix;
DROP TABLE delta_changes;
DROP TABLE changed_ids;
DROP TABLE signed_delta;
COMMIT;
