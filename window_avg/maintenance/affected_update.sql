BEGIN TRANSACTION;

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;

-- calculate affected row's adjustments (where id > insert id)
CREATE TEMP TABLE adjustments AS
SELECT m.id, SUM(d.amount) AS adjusted_sum, COUNT(d.amount) as adjusted_count
FROM mv m 
JOIN signed_delta d ON m.account = d.account AND d.id <= m.id -- find affected row
WHERE m.id NOT IN (SELECT id FROM changed_ids)
GROUP BY m.id 
HAVING SUM(d.w * d.amount) <> 0;

-- calculate new row's value
CREATE TEMP TABLE new_rows AS
WITH added AS (
    -- inserted or updated rows
    SELECT id, account, amount FROM signed_delta
    WHERE w > 0
), seeded AS (
    -- find previous SUM and COUNT
    SELECT a.*, SUM(o.amount) AS old_sum, COUNT(o.amount) AS old_count
    FROM added a LEFT JOIN LATERAL (
        SELECT m.amount FROM mv m
        WHERE m.account = a.account AND m.id <= a.id
        ORDER BY m.id DESC LIMIT 1
    ) o ON true
)
SELECT s.id, s.account, s.amount,
       s.old_sum + SUM(d.amount) AS new_sum,
       s.old_count + COUNT(d.amount) AS new_count
FROM seeded s LEFT JOIN signed_delta d ON s.account = d.account AND d.id <= s.id
GROUP BY s.id, s.account, s.amount, s.old_sum, s.old_count;

DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET window_avg = mv.amount + a.adjusted_sum / COUNT(mv.amount) + adjusted_count
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT id, account, amount, new_sum / new_count as window_avg FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE changed_ids;
DROP TABLE signed_delta;
COMMIT;
