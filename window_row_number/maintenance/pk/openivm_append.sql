BEGIN TRANSACTION;

-- Accounts whose new rows all come strictly after the existing rows (insert-only batch).
-- Old rows never see a later row in their frame, so they keep their values.
CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account_id, MIN(ts) AS first_ts
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0) -- insert-only batch
    GROUP BY account_id
), prior AS (
    SELECT m.account_id, MAX(m.ts) AS last_ts
    FROM mv m JOIN incoming i USING (account_id)
    GROUP BY m.account_id
)
SELECT i.account_id
FROM incoming i LEFT JOIN prior p USING (account_id)
WHERE p.last_ts IS NULL OR i.first_ts > p.last_ts;

-- Fallback: recompute every other touched account_id
CREATE TEMP TABLE rebuild_accounts AS
SELECT account_id FROM signed_delta
EXCEPT
SELECT account_id FROM append_seeds;

DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account_id, ts, amount,
       ROW_NUMBER(ORDER BY amount, ts, id) OVER (
           PARTITION BY account_id ORDER BY ts, id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_row_number
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

-- append: position of a new row x in its frame sorted by amount (NULLS LAST)
--   = old rows sorted before x + new rows sorted before x + 1
-- Old rows precede every new row in the frame, so old peers (equal amount) sort before x.
INSERT INTO mv
WITH suffix AS (
    SELECT d.id, d.account_id, d.ts, d.amount,
           ROW_NUMBER(ORDER BY d.amount, d.ts, d.id) OVER (
               PARTITION BY d.account_id ORDER BY d.ts, d.id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS local_row_number
    FROM signed_delta d JOIN append_seeds s USING (account_id)
    WHERE d.w > 0
)
SELECT x.id, x.account_id, x.ts, x.amount,
       (SELECT COUNT(*) FROM mv m
        WHERE m.account_id = x.account_id
          AND (x.amount IS NULL OR m.amount <= x.amount)) -- old rows before x
       + x.local_row_number AS window_row_number
FROM suffix x;

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
