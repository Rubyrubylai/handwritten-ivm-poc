-- A NULL amount becomes 7. Every selected row changes.
UPDATE transactions SET amount = COALESCE(amount, 0) + 7
WHERE id IN (
    SELECT id FROM transactions
    ORDER BY hash(id, getvariable('benchmark_batch'), 'selection'), id
    LIMIT (getvariable('operation_count'))
);
