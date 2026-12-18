CREATE TEMP TABLE change_values AS
SELECT id,
       CAST(hash(id, getvariable('benchmark_batch'), 'amount') % 2001 AS BIGINT) - 1000 AS amount
FROM transactions
ORDER BY hash(id, getvariable('benchmark_batch'), 'selection'), id
LIMIT (getvariable('amount_updates'));

UPDATE transactions SET amount = v.amount FROM change_values v WHERE transactions.id = v.id;
UPDATE transactions SET amount = amount + 7 WHERE id IN (SELECT id FROM change_values);
UPDATE transactions SET amount = NULL WHERE id IN (
    SELECT id FROM change_values WHERE id % 7 = 0
);
DROP TABLE change_values;
