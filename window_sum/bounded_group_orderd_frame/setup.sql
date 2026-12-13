CREATE VIEW mv_query AS
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account
           ORDER BY id
           GROUPS BETWEEN 1 PRECEDING AND 2 FOLLOWING
       ) AS running_total
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;
