DELETE FROM transactions WHERE rowid IN (
    SELECT rowid FROM transactions
    ORDER BY hash(rowid, getvariable('benchmark_batch'), 'remove'), rowid
    LIMIT (getvariable('operation_count'))
);
