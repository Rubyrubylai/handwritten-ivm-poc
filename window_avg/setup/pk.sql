CREATE VIEW mv_query AS
SELECT id, account_id, ts, amount,
       AVG(amount) OVER (
           PARTITION BY account_id ORDER BY ts, id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_avg
FROM transactions;

CREATE TABLE mv AS SELECT * FROM mv_query;

-- intermediate state store sum and count
CREATE TABLE openivm_mv AS
SELECT id, account_id, ts,
       COALESCE(SUM(amount) OVER w, 0) AS run_sum,
       COUNT(amount) OVER w AS run_count
FROM transactions
WINDOW w AS (
    PARTITION BY account_id ORDER BY ts, id
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
);
