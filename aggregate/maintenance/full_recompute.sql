-- Rebuild the same physical state, without delta preparation.
BEGIN TRANSACTION;
DELETE FROM mv_sum_state;
INSERT INTO mv_sum_state
SELECT id, account, SUM(amount) AS total_amount, COUNT(*) AS row_count
FROM sales
GROUP BY id, account;
COMMIT;
