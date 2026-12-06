-- Simplified native OpenIVM refresh for the PoC's cumulative SUM.
-- Run after delta.sql. sales has the new rows, mv has the old result,
-- and signed_delta stands in for OpenIVM's logged inserts and deletes.
-- The example assumes a unique id and non-null account and amount.

CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account, MIN(id) AS first_id
    FROM signed_delta
    WHERE w > 0
      AND COALESCE(getvariable('openivm_running_window_incremental'), false)
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account
), prior AS (
    SELECT m.account, MAX(m.id) AS last_id,
           MAX_BY(m.running_total, m.id) AS prior_total
    FROM mv m JOIN incoming i USING (account)
    GROUP BY m.account
)
SELECT i.account, COALESCE(p.prior_total, 0) AS prior_total
FROM incoming i LEFT JOIN prior p USING (account)
WHERE p.last_id IS NULL OR i.first_id > p.last_id;

-- Recompute affected accounts unless all their changes qualify for append.
-- With the setting off (the default), this includes every affected account.
CREATE TEMP TABLE rebuild_accounts AS
SELECT account FROM signed_delta
EXCEPT
SELECT account FROM append_seeds;

DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

-- The window runs over the incoming rows only. Each account contributes
-- one prior total, joined by account equality.
INSERT INTO mv
SELECT d.id, d.account, d.amount,
       s.prior_total + SUM(d.amount) OVER (
           PARTITION BY d.account ORDER BY d.id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM signed_delta d JOIN append_seeds s USING (account)
WHERE d.w > 0;

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
COMMIT;
