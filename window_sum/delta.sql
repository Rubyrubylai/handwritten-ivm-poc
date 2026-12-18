-- INSERT = +1; DELETE = -1; UPDATE = old -1 / new +1
CREATE TEMP TABLE signed_delta AS
SELECT *, 1 AS w FROM (SELECT * FROM transactions EXCEPT ALL SELECT * FROM transactions_before)
UNION ALL
SELECT *, -1 AS w FROM (SELECT * FROM transactions_before EXCEPT ALL SELECT * FROM transactions);

-- Evaluated inside the timed methods that need one unambiguous prefix per ts.
-- Both the old and new partitions matter for updates, deletes and account moves.
CREATE OR REPLACE TEMP VIEW sum_rebuild_accounts AS
WITH touched AS (SELECT DISTINCT account_id FROM signed_delta)
SELECT account_id FROM mv SEMI JOIN touched USING (account_id)
GROUP BY account_id, ts HAVING COUNT(*) > 1 OR COUNT(amount) = 0
UNION
SELECT account_id FROM transactions SEMI JOIN touched USING (account_id)
GROUP BY account_id, ts HAVING COUNT(*) > 1 OR COUNT(amount) = 0;
