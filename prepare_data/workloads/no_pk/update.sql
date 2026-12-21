-- A NULL amount becomes 7. Every selected row changes.
UPDATE transactions SET amount = COALESCE(amount, 0) + 7
WHERE rowid IN (
    SELECT rowid FROM transactions
    ORDER BY hash(rowid, getvariable('benchmark_batch'), 'selection'), rowid
    LIMIT (getvariable('operation_count'))
);
