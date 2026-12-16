BEGIN TRANSACTION;

CREATE TEMP TABLE changed_groups AS SELECT DISTINCT account, id FROM signed_delta;

-- find the affected row in the same account
CREATE TEMP TABLE adjustments AS
SELECT g.account, g.id, SUM(d.w * (d.amount IS NOT NULL)::INT) AS adjustment
FROM (SELECT DISTINCT account, id FROM mv) g
JOIN signed_delta d ON g.account = d.account AND d.id < g.id -- find affected groups
WHERE (g.account, g.id) NOT IN (SELECT account, id FROM changed_groups)
GROUP BY g.account, g.id HAVING SUM(d.w * (d.amount IS NOT NULL)::INT) <> 0;

-- new rows = old rows of the group + inserted - deleted
CREATE TEMP TABLE new_rows AS
WITH group_rows AS (
    (SELECT m.id, m.account, m.amount FROM mv m SEMI JOIN changed_groups c USING (account, id) -- old rows of the group
     UNION ALL
     SELECT id, account, amount FROM signed_delta WHERE w > 0) -- inserted
    EXCEPT ALL
    SELECT id, account, amount FROM signed_delta WHERE w < 0 -- deleted
), seeded AS ( -- starting point
    SELECT c.account, c.id,
           COALESCE((SELECT MAX(m.window_count) FROM mv m -- old count before it
                     WHERE m.account = c.account AND m.id < c.id), 0) 
         + COALESCE((SELECT SUM(d.w * (d.amount IS NOT NULL)::INT) FROM signed_delta d -- net changes before it
                     WHERE d.account = c.account AND d.id < c.id), 0) AS seed
    FROM changed_groups c
)
SELECT r.id, r.account, r.amount,
       s.seed + COUNT(r.amount) OVER (
           PARTITION BY r.account, r.id ORDER BY r.amount
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_count -- calculate row's count within the group
FROM group_rows r JOIN seeded s USING (account, id);

DELETE FROM mv WHERE (account, id) IN (SELECT account, id FROM changed_groups);
UPDATE mv SET window_count = mv.window_count + a.adjustment
FROM adjustments a WHERE mv.account = a.account AND mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE changed_groups;
DROP TABLE signed_delta;
COMMIT;
