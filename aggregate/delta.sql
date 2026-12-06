-- Snapshot-derived net delta, standing in for OpenIVM's change log.
-- INSERT = +1; DELETE = -1; UPDATE = old -1 / new +1.
BEGIN TRANSACTION;
CREATE TEMP TABLE signed_delta AS
SELECT *, 1 AS w FROM (SELECT * FROM sales EXCEPT ALL SELECT * FROM sales_before)
UNION ALL
SELECT *, -1 AS w FROM (SELECT * FROM sales_before EXCEPT ALL SELECT * FROM sales);
