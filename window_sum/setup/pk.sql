-- unbounded preceding to current row and current row to unbounded following should be similar
CREATE VIEW mv_query AS
SELECT id, account_id, ts, amount,
       SUM(amount) OVER (
           PARTITION BY account_id
           ORDER BY ts
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_sum
FROM transactions;

CREATE TABLE mv AS SELECT * FROM mv_query;
