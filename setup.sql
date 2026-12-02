SET threads = 1;
CREATE TABLE sales (id INTEGER PRIMARY KEY, account INTEGER NOT NULL, amount BIGINT NOT NULL);
INSERT INTO sales
SELECT i, i % 10, 10 + i % 100
FROM range(1, 10001) t(i);

CREATE VIEW mv_query AS
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;
