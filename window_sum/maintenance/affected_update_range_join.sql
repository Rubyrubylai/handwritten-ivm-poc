-- for rows whose values have not changed directly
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
-- calculate each row's total change
CREATE TEMP TABLE delta_amounts AS
SELECT account, id, SUM(w * amount) AS change
FROM signed_delta GROUP BY account, id
HAVING SUM(w * amount) <> 0;

-- calculate affected row's adjustments (where id > insert id)
CREATE TEMP TABLE adjustments AS
SELECT m.id, SUM(d.change) AS adjustment
FROM mv m JOIN delta_amounts d ON m.account = d.account AND d.id <= m.id -- find affected row
WHERE m.id NOT IN (SELECT id FROM changed_ids)
GROUP BY m.id HAVING SUM(d.change) <> 0;

-- calculate new row's value
CREATE TEMP TABLE new_rows AS
WITH added AS (
    -- inserted or updated rows
    SELECT id, account, amount FROM signed_delta
    WHERE w > 0 AND account NOT IN (SELECT account FROM null_accounts)
), seeded AS (
    -- find previous window_sum (faster than asof)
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
