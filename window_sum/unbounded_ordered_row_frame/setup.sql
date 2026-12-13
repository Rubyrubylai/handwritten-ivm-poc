-- unbounded preceding to current row and current row to unbounded following should be similar
CREATE VIEW mv_query AS
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account
           ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;
