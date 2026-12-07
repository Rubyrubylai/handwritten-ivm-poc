-- Simplified OpenIVM reference: recompute all rows in affected accounts.
-- Run after delta.sql has prepared the delta tables.
-- This rebuilds affected accounts, not the entire MV.
BEGIN TRANSACTION;

CREATE TEMP TABLE rebuild_accounts AS
SELECT DISTINCT account FROM signed_delta;

DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
