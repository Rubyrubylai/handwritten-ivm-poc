INSERT INTO transactions
SELECT getvariable('next_id') + i, account_id, ts, amount FROM incoming ORDER BY i;
SET VARIABLE next_id = getvariable('next_id') + getvariable('operation_count');
DROP TABLE incoming;
