-- INSERT = +1; DELETE = -1; UPDATE = old -1 / new +1
BEGIN TRANSACTION;
CREATE TEMP TABLE signed_delta AS
SELECT *, 1 AS w FROM (SELECT * FROM sales EXCEPT ALL SELECT * FROM sales_before)
UNION ALL
SELECT *, -1 AS w FROM (SELECT * FROM sales_before EXCEPT ALL SELECT * FROM sales);

CREATE TEMP TABLE changed_ids AS SELECT DISTINCT id FROM signed_delta;
-- group signed deltas by partition key (account) and ordering key (id)
CREATE TEMP TABLE delta_amounts AS
SELECT account, id, SUM(w * amount) AS change
FROM signed_delta GROUP BY account, id
HAVING SUM(w * amount) <> 0;
