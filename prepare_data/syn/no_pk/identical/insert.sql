-- Two fully identical rows inserted in the same batch (no column can tell them apart).
-- Run with --batches 2 to also retract one copy of each pair.

-- Batch 1: insert identical pairs
-- Middle of account 1 (between 00:00:02 and 00:00:06): later rows shift by 2 * 15.
INSERT INTO transactions SELECT 1, TIMESTAMP '2024-01-01 00:00:04', 15
FROM range(2) WHERE getvariable('benchmark_batch') = 1;
-- After the last row of account 2: a pure append.
INSERT INTO transactions SELECT 2, TIMESTAMP '2024-01-01 00:00:09', 5
FROM range(2) WHERE getvariable('benchmark_batch') = 1;

-- Batch 2: delete exactly one copy of each pair. A value predicate would hit
-- both copies, so pick one physical row by rowid.
DELETE FROM transactions WHERE getvariable('benchmark_batch') = 2 AND rowid = (
    SELECT MIN(rowid) FROM transactions
    WHERE account_id = 1 AND ts = TIMESTAMP '2024-01-01 00:00:04' AND amount = 15);
DELETE FROM transactions WHERE getvariable('benchmark_batch') = 2 AND rowid = (
    SELECT MIN(rowid) FROM transactions
    WHERE account_id = 2 AND ts = TIMESTAMP '2024-01-01 00:00:09' AND amount = 5);
