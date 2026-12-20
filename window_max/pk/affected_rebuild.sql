BEGIN TRANSACTION;

CREATE TEMP TABLE del AS SELECT id, account_id, ts, amount FROM signed_delta WHERE w < 0;
CREATE TEMP TABLE ins AS SELECT id, account_id, ts, amount FROM signed_delta WHERE w > 0;

-- (account_id, from_key, seed): only take the position where the recompute starts
CREATE TEMP TABLE starts AS
SELECT c.account_id, (c.ts, c.id) AS from_key, m.window_max AS seed
FROM (
    SELECT id, account_id, ts, amount, FALSE AS is_ins FROM del
    UNION ALL
    SELECT id, account_id, ts, amount, TRUE AS is_ins FROM ins
) c ASOF LEFT JOIN mv m ON c.account_id = m.account_id AND (c.ts, c.id) > (m.ts, m.id) -- find prev
WHERE c.is_ins
   OR (c.amount IS NOT NULL
       AND (m.window_max IS NULL OR c.amount > m.window_max)) -- delete > prev
QUALIFY ROW_NUMBER() OVER (PARTITION BY c.account_id ORDER BY c.ts, c.id) = 1;

DELETE FROM mv WHERE id IN (SELECT id FROM del);

-- recompute rows from the start id: old rows that are kept + new rows
CREATE TEMP TABLE fix AS
WITH suffix AS (
    SELECT m.id, m.account_id, m.ts, m.amount, m.window_max AS old_max, FALSE AS is_new -- affected row
    FROM mv m JOIN starts s ON m.account_id = s.account_id AND (m.ts, m.id) >= s.from_key
    UNION ALL
    SELECT id, account_id, ts, amount, NULL, TRUE -- inserted row
    FROM ins
)
SELECT x.id, x.account_id, x.ts, x.amount, x.old_max, x.is_new,
       GREATEST(s.seed, MAX(x.amount) OVER (
           PARTITION BY x.account_id
           ORDER BY x.ts, x.id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       )) AS new_max
FROM suffix x JOIN starts s ON x.account_id = s.account_id;

-- update affected row (only whose value has changed)
UPDATE mv SET window_max = f.new_max
FROM fix f
WHERE NOT f.is_new AND mv.id = f.id AND f.new_max IS DISTINCT FROM f.old_max;

-- insert new row
INSERT INTO mv
SELECT id, account_id, ts, amount, new_max FROM fix WHERE is_new;

DROP TABLE del;
DROP TABLE ins;
DROP TABLE starts;
DROP TABLE fix;
DROP TABLE signed_delta;
COMMIT;
