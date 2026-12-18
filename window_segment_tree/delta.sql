CREATE TEMP TABLE signed_delta AS
SELECT *, 1 AS w FROM (SELECT * FROM transactions EXCEPT ALL SELECT * FROM transactions_before)
UNION ALL
SELECT *, -1 AS w FROM (SELECT * FROM transactions_before EXCEPT ALL SELECT * FROM transactions);
