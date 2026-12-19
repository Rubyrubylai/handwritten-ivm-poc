INSERT INTO transactions
SELECT account_id, ts, amount FROM incoming ORDER BY i;
DROP TABLE incoming;
