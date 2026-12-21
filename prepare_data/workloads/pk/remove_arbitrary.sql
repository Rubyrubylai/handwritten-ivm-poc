DELETE FROM transactions WHERE id IN (
    SELECT id FROM transactions
    ORDER BY hash(id, getvariable('benchmark_batch'), 'remove'), id
    LIMIT (getvariable('operation_count'))
);
