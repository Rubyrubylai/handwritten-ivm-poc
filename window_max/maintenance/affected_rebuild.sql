BEGIN TRANSACTION;

CREATE TEMP TABLE del AS SELECT id, account, amount FROM signed_delta WHERE w < 0;
CREATE TEMP TABLE ins AS SELECT id, account, amount FROM signed_delta WHERE w > 0;

-- (account, from_id, seed): only take the id where the recompute starts
CREATE TEMP TABLE starts AS
SELECT c.account, c.id AS from_id, m.window_max AS seed
FROM (
    SELECT id, account, amount, FALSE AS is_ins FROM del
    UNION ALL
    SELECT id, account, amount, TRUE AS is_ins FROM ins
) c ASOF LEFT JOIN mv m ON c.account = m.account AND c.id > m.id -- find prev
WHERE c.is_ins
   OR (c.amount IS NOT NULL
       AND (m.window_max IS NULL OR c.amount > m.window_max)) -- delete > prev
QUALIFY ROW_NUMBER() OVER (PARTITION BY c.account ORDER BY c.id) = 1;

DELETE FROM mv WHERE id IN (SELECT id FROM del);

-- recompute rows from the start id: old rows that are kept + new rows
CREATE TEMP TABLE fix AS
WITH suffix AS (
    SELECT m.id, m.account, m.amount, m.window_max AS old_max, FALSE AS is_new -- affected row
    FROM mv m JOIN starts s ON m.account = s.account AND m.id >= s.from_id
    UNION ALL
    SELECT id, account, amount, NULL, TRUE -- inserted row
    FROM ins
)
SELECT x.id, x.account, x.amount, x.old_max, x.is_new,
       GREATEST(s.seed, MAX(x.amount) OVER (
           PARTITION BY x.account
           ORDER BY x.id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       )) AS new_max
FROM suffix x JOIN starts s ON x.account = s.account;

-- update affected row (only whose value has changed)
UPDATE mv SET window_max = f.new_max
FROM fix f
WHERE NOT f.is_new AND mv.id = f.id AND f.new_max IS DISTINCT FROM f.old_max;

-- insert new row
INSERT INTO mv
SELECT id, account, amount, new_max FROM fix WHERE is_new;

DROP TABLE del;
DROP TABLE ins;
DROP TABLE starts;
DROP TABLE fix;
DROP TABLE signed_delta;
COMMIT;
