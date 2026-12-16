BEGIN TRANSACTION;

-- Accounts whose new rows all come strictly after the existing rows (insert-only batch).
-- Old rows never see a later row in their frame, so they keep their values.
CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account, MIN(id) AS first_id
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0) -- insert-only batch
    GROUP BY account
), prior AS (
    SELECT m.account, MAX(m.id) AS last_id
    FROM mv m JOIN incoming i USING (account)
    GROUP BY m.account
)
SELECT i.account
FROM incoming i LEFT JOIN prior p USING (account)
WHERE p.last_id IS NULL OR i.first_id > p.last_id;

-- Fallback: recompute every other touched account
CREATE TEMP TABLE rebuild_accounts AS
SELECT account FROM signed_delta
EXCEPT
SELECT account FROM append_seeds;

DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       ROW_NUMBER(ORDER BY amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_row_number
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

-- append: position of a new row x in its frame sorted by amount (NULLS LAST)
--   = old rows sorted before x + new rows sorted before x + 1
-- Old rows precede every new row in the frame, so old peers (equal amount) sort before x.
INSERT INTO mv
WITH suffix AS (
    SELECT d.id, d.account, d.amount,
           ROW_NUMBER(ORDER BY d.amount) OVER (
               PARTITION BY d.account ORDER BY d.id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS local_row_number
    FROM signed_delta d JOIN append_seeds s USING (account)
    WHERE d.w > 0
)
SELECT x.id, x.account, x.amount,
       (SELECT COUNT(*) FROM mv m
        WHERE m.account = x.account
          AND (x.amount IS NULL OR m.amount <= x.amount)) -- old rows before x
       + x.local_row_number AS window_row_number
FROM suffix x;

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
