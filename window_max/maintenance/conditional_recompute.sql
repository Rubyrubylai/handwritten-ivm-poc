BEGIN TRANSACTION;

-- only consider fixed start point now (ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)

-- condition1: insert into arbitrary position (delta +1)
-- calculate insert value -> max(insert value, prev value)
-- if insert value > next value -> recompute the whole partition

-- condition2: delete from arbitrary position (delta -1)
-- if delete value > prev value -> recompute the whole partition

CREATE TEMP TABLE del AS SELECT id, account, amount FROM signed_delta WHERE w < 0;
CREATE TEMP TABLE ins AS SELECT id, account, amount FROM signed_delta WHERE w > 0;

-- kept is for finding the next row
CREATE TEMP TABLE kept AS
SELECT * FROM mv
WHERE account IN (SELECT account FROM ins)
  AND id NOT IN (SELECT id FROM del);

-- rebuild
CREATE TEMP TABLE rebuild_accounts AS
-- condition2: delete > prev, or prev is NULL
SELECT d.account
-- use asof left join: if we cannot find prev row, it is the first row
FROM del d ASOF LEFT JOIN mv m ON d.account = m.account AND d.id > m.id -- find prev
WHERE d.amount IS NOT NULL
  AND (m.window_max IS NULL OR d.amount > m.window_max)
UNION
-- condition1: insert > next, or next is NULL
SELECT i.account
-- use asof join: if we cannot find next row, then it just append -> no need to rebuild partition
FROM ins i ASOF JOIN kept k ON i.account = k.account AND i.id < k.id -- find next
WHERE i.amount IS NOT NULL
  AND (k.window_max IS NULL OR i.amount > k.window_max);

-- new row
-- by prev max and current max
CREATE TEMP TABLE new_rows AS
SELECT i.id, i.account, i.amount,
       GREATEST(k.window_max, MAX(i.amount) OVER ( -- running max over delta
           PARTITION BY i.account
           ORDER BY i.id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       )) AS window_max
FROM ins i ASOF LEFT JOIN kept k ON i.account = k.account AND i.id > k.id -- find prev
WHERE i.account NOT IN (SELECT account FROM rebuild_accounts);

DELETE FROM mv
WHERE id IN (SELECT id FROM del)
   OR account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       MAX(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_max
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv SELECT * FROM new_rows;

DROP TABLE del;
DROP TABLE ins;
DROP TABLE kept;
DROP TABLE rebuild_accounts;
DROP TABLE new_rows;
DROP TABLE signed_delta;
COMMIT;
