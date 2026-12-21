-- Remove one latest row per account before taking a second from any account.
-- id breaks timestamp ties only for selecting a single row.
DELETE FROM transactions WHERE id IN (
    SELECT id FROM transactions
    ORDER BY ROW_NUMBER() OVER (PARTITION BY account_id ORDER BY ts DESC, id DESC),
             hash(account_id, getvariable('benchmark_batch'), 'tail'), account_id
    LIMIT (getvariable('operation_count'))
);
