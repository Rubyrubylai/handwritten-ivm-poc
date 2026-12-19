-- Remove one latest row per account before taking a second from any account.
-- rowid breaks timestamp ties only for selecting a single physical copy.
DELETE FROM transactions WHERE rowid IN (
    SELECT rowid FROM transactions
    ORDER BY ROW_NUMBER() OVER (PARTITION BY account_id ORDER BY ts DESC, rowid DESC),
             hash(account_id, getvariable('benchmark_batch'), 'tail'), account_id
    LIMIT (getvariable('operation_count'))
);
