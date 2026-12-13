CREATE VIEW mv_query AS
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account
           ORDER BY id
           GROUPS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;
