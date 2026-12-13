-- precompute cumulative deltas so each MV row can look up its adjustment
BEGIN TRANSACTION;

-- NULL handling: partitions with a NULL amount (before or after the delta) are recomputed.
-- Without NULL, every window_sum is non-null, so the incremental part can treat it as a number.
CREATE TEMP TABLE null_accounts AS
SELECT account FROM mv
WHERE amount IS NULL AND account IN (SELECT account FROM signed_delta)
UNION
SELECT account FROM signed_delta WHERE amount IS NULL;

DELETE FROM signed_delta WHERE account IN (SELECT account FROM null_accounts);

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;
-- group signed deltas by partition key (account) and ordering key (id)
CREATE TEMP TABLE delta_amounts AS
SELECT account, id, SUM(w * amount) AS change
FROM signed_delta GROUP BY account, id
HAVING SUM(w * amount) <> 0;

CREATE TEMP TABLE delta_prefix AS
SELECT account, id,
       SUM(change) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS adjustment
FROM delta_amounts;

-- since the MV stores cumulative sums, each delta affects its own row and all following rows in the same account
-- for rows whose values have not changed directly
CREATE TEMP TABLE adjustments AS
SELECT m.id, d.adjustment
FROM mv m ASOF LEFT JOIN delta_prefix d
    ON m.account = d.account AND d.id <= m.id
WHERE m.id NOT IN (SELECT id FROM changed_ids) AND d.adjustment <> 0;

-- all previous rows in the same account need to be accumulated
CREATE TEMP TABLE new_rows AS
WITH added AS (
    -- inserted or updated rows (deleted ids have no w > 0 row)
    SELECT id, account, amount FROM signed_delta
    WHERE w > 0 AND account NOT IN (SELECT account FROM null_accounts)
)
SELECT s.id, s.account, s.amount,
       COALESCE(o.window_sum, 0) + COALESCE(d.adjustment, 0) AS window_sum
FROM added s
ASOF LEFT JOIN mv o ON s.account = o.account AND o.id <= s.id -- old accumulated data
ASOF LEFT JOIN delta_prefix d ON s.account = d.account AND d.id <= s.id; -- accumulated delta
DROP TABLE delta_prefix;

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET window_sum = mv.window_sum + a.adjustment
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

-- recompute partitions with a NULL amount
DELETE FROM mv WHERE account IN (SELECT account FROM null_accounts);
INSERT INTO mv
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_sum
FROM sales
WHERE account IN (SELECT account FROM null_accounts);

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE delta_amounts;
DROP TABLE changed_ids;
DROP TABLE null_accounts;
DROP TABLE signed_delta;
COMMIT;
