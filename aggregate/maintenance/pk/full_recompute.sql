BEGIN TRANSACTION;
DELETE FROM mv_sum_state;
INSERT INTO mv_sum_state
SELECT id, account_id, SUM(amount) AS total_amount, COUNT(*) AS row_count, COUNT(amount) AS non_null_count
FROM transactions
GROUP BY id, account_id;
COMMIT;
