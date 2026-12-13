CREATE VIEW mv_query AS
SELECT id, account, amount,
       COUNT(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_count
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;
