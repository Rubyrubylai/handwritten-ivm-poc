CREATE VIEW mv_query AS
SELECT id, account, amount,
       AVG(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_avg
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;

-- intermediate state store sum and count
CREATE TABLE openivm_mv AS
SELECT id, account,
       COALESCE(SUM(amount) OVER w, 0) AS run_sum,
       COUNT(amount) OVER w AS run_count
FROM sales
WINDOW w AS (
    PARTITION BY account ORDER BY id
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
);
