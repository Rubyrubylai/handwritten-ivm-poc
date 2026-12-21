CREATE VIEW mv_sum_query AS
SELECT id, account_id, SUM(amount) AS total_amount
FROM transactions
GROUP BY id, account_id;

CREATE TABLE mv_sum_state AS
SELECT id, account_id, SUM(amount) AS total_amount, COUNT(*) AS row_count, COUNT(amount) AS non_null_count
FROM transactions
GROUP BY id, account_id;

CREATE VIEW mv_sum AS
SELECT id, account_id, total_amount FROM mv_sum_state;
