BEGIN TRANSACTION;

-- only consider fixed start point now (ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
-- only update the rows whose window_max actually changes

-- condition1: insert into arbitrary position (delta +1)
-- calculate insert value -> max(insert value, prev value)
-- if insert value > next value -> update the value (value < insert value)

-- condition2: delete from arbitrary position (delta -1)
-- if delete value > prev value -> update the value (value == delete value)
--   new = max(prev, max(max in (delete id, current id]))

CREATE TEMP TABLE del AS SELECT id, account_id, ts, amount FROM signed_delta WHERE w < 0;
CREATE TEMP TABLE ins AS SELECT id, account_id, ts, amount FROM signed_delta WHERE w > 0;

-- condition2: delete > prev, or prev is NULL
CREATE TEMP TABLE del_seeds AS
SELECT d.account_id, (d.ts, d.id) AS from_key, m.window_max AS seed
FROM del d ASOF LEFT JOIN mv m ON d.account_id = m.account_id AND (d.ts, d.id) > (m.ts, m.id) -- find prev
WHERE d.amount IS NOT NULL
  AND (m.window_max IS NULL OR d.amount > m.window_max) -- delete > prev
QUALIFY ROW_NUMBER() OVER (PARTITION BY d.account_id ORDER BY d.ts, d.id) = 1; -- -- only take the position where the recompute starts

DELETE FROM mv WHERE id IN (SELECT id FROM del);

-- update value after from_key
-- TODO: can be optimizied?
UPDATE mv SET window_max = f.new_max
FROM (
    SELECT m.id, m.window_max AS old_max,
           GREATEST(s.seed, MAX(m.amount) OVER (
               PARTITION BY m.account_id
               ORDER BY m.ts, m.id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           )) AS new_max
    FROM mv m JOIN del_seeds s ON m.account_id = s.account_id AND (m.ts, m.id) > s.from_key
) f
WHERE mv.id = f.id AND f.new_max IS DISTINCT FROM f.old_max; -- only update whose value has changed

-- condition1: insert > next, or next is NULL
-- TODO: can be optimized?
CREATE TEMP TABLE ins_fix AS
WITH seeded AS (
    -- for every inserted row, get max of its previous existing row
    SELECT i.id, i.account_id, i.ts, i.amount, m.window_max AS seed
    FROM ins i ASOF LEFT JOIN mv m ON i.account_id = m.account_id AND (i.ts, i.id) > (m.ts, m.id) -- find prev
), starts AS (
    SELECT account_id,
           MIN((ts, id)) AS from_key, -- take the position where the recompute starts
           MAX(amount) AS max_ins -- largest inserted value in the partition
    FROM ins GROUP BY account_id
), merged AS (
    -- (id, account_id, ts, amount, prior_max, is_new)
    SELECT id, account_id, ts, amount, seed AS prior_max, TRUE AS is_new -- inserted row
    FROM seeded
    UNION ALL
    SELECT m.id, m.account_id, m.ts, m.amount, m.window_max, FALSE -- affected row
    FROM mv m JOIN starts s ON m.account_id = s.account_id AND (m.ts, m.id) > s.from_key
    -- skip rows that cannot change: prior_max >= every inserted value
    WHERE s.max_ins IS NOT NULL
      AND (m.window_max IS NULL OR m.window_max < s.max_ins)
), ran AS (
    -- calculate running max
    SELECT *,
           MAX(CASE WHEN is_new THEN amount END) OVER (
               PARTITION BY account_id
               ORDER BY ts, id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS ins_max
    FROM merged
)
SELECT id, account_id, ts, amount, is_new, prior_max,
       GREATEST(prior_max, ins_max) AS new_max
FROM ran;

-- update affected row
UPDATE mv SET window_max = f.new_max
FROM ins_fix f
WHERE NOT f.is_new AND mv.id = f.id AND f.new_max IS DISTINCT FROM f.prior_max;

-- insert new row
INSERT INTO mv
SELECT id, account_id, ts, amount, new_max FROM ins_fix WHERE is_new;

DROP TABLE del;
DROP TABLE ins;
DROP TABLE del_seeds;
DROP TABLE ins_fix;
DROP TABLE signed_delta;
COMMIT;
