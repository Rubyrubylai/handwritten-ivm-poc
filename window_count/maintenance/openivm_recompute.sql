BEGIN TRANSACTION;

CREATE TEMP TABLE rebuild_accounts AS
SELECT DISTINCT account_id FROM signed_delta;

DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account_id, ts, amount,
       COUNT(amount) OVER (
           PARTITION BY account_id ORDER BY ts, id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_count
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
