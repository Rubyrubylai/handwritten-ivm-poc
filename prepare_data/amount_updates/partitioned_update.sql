-- rowid is only used by the workload driver to change individual copies.
-- It is never projected into transactions, signed_delta or the materialized view.
UPDATE transactions SET amount = COALESCE(amount, 0) + 7
WHERE rowid IN (
    SELECT rowid FROM transactions
    ORDER BY hash(rowid, getvariable('benchmark_batch'), 'selection'), rowid
    LIMIT (getvariable('amount_updates'))
);
