-- INSERT = +1; DELETE = -1; UPDATE = old -1 / new +1.
CREATE TEMP TABLE signed_delta AS
SELECT *, 1 AS w FROM (SELECT * FROM transactions EXCEPT ALL SELECT * FROM transactions_before)
UNION ALL
SELECT *, -1 AS w FROM (SELECT * FROM transactions_before EXCEPT ALL SELECT * FROM transactions);
