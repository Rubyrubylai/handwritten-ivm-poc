-- precompute cumulative deltas so each MV row can look up its adjustment
BEGIN TRANSACTION;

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
    SELECT * FROM sales WHERE id IN (SELECT id FROM changed_ids)
)
SELECT s.id, s.account, s.amount,
       COALESCE(o.running_total, 0) + COALESCE(d.adjustment, 0) AS running_total
FROM added s
ASOF LEFT JOIN mv o ON s.account = o.account AND o.id <= s.id -- old accumulated data
ASOF LEFT JOIN delta_prefix d ON s.account = d.account AND d.id <= s.id; -- accumulated delta
DROP TABLE delta_prefix;

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET running_total = mv.running_total + a.adjustment
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE delta_amounts;
DROP TABLE changed_ids;
DROP TABLE signed_delta;
COMMIT;
