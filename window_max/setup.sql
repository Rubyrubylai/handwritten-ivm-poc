CREATE VIEW mv_query AS
SELECT id, account_id, ts, amount,
       MAX(amount) OVER (
           PARTITION BY account_id
           ORDER BY ts, id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_max
FROM transactions;

CREATE TABLE mv AS SELECT * FROM mv_query;
