CREATE VIEW mv_query AS
SELECT id, account, amount,
       ROW_NUMBER(ORDER BY amount) OVER (
           PARTITION BY account 
           ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_row_number
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;
