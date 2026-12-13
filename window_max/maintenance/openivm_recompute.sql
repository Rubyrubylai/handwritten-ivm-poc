BEGIN TRANSACTION;

-- Recompute only the accounts (partitions) touched by the delta.
CREATE TEMP TABLE rebuild_accounts AS
SELECT DISTINCT account FROM signed_delta;

DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       MAX(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_max
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
