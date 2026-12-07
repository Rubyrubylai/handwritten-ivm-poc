CREATE VIEW mv_sum_query AS
SELECT id, account, SUM(amount) AS total_amount
FROM sales
GROUP BY id, account;

CREATE TABLE mv_sum_state AS
SELECT id, account, SUM(amount) AS total_amount, COUNT(*) AS row_count
FROM sales
GROUP BY id, account;

CREATE VIEW mv_sum AS
SELECT id, account, total_amount FROM mv_sum_state;
