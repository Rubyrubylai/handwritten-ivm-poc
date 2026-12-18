BEGIN TRANSACTION;

CREATE TEMP TABLE changed_groups AS SELECT DISTINCT account_id, id FROM signed_delta;

-- row number = 1 + 前面 amount ≤ 自己的列數
-- calculate affected rows
UPDATE mv SET window_row_number = mv.window_row_number + a.adjustment
FROM (
    SELECT m.rowid AS rid, SUM(d.w) AS adjustment
    FROM mv m JOIN signed_delta d
      ON d.account_id = m.account_id AND (d.ts, d.id) < (m.ts, m.id)
     AND (m.amount IS NULL OR d.amount <= m.amount) -- only the amount that is smaller than itself will affect the row
    WHERE (m.account_id, m.id) NOT IN (SELECT account_id, id FROM changed_groups)
    GROUP BY m.rowid HAVING SUM(d.w) <> 0
) a
WHERE mv.rowid = a.rid;

-- recalculate new rows
DELETE FROM mv WHERE (account_id, id) IN (SELECT account_id, id FROM changed_groups);

INSERT INTO mv
SELECT id, account_id, ts, amount, window_row_number
FROM (
    SELECT id, account_id, ts, amount,
           ROW_NUMBER(ORDER BY amount, ts, id) OVER (
               PARTITION BY account_id ORDER BY ts, id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS window_row_number
    FROM transactions
    WHERE account_id IN (SELECT account_id FROM changed_groups)
)
WHERE (account_id, id) IN (SELECT account_id, id FROM changed_groups);

DROP TABLE changed_groups;
DROP TABLE signed_delta;
COMMIT;
