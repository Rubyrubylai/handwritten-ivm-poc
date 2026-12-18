-- Changes for a table without a primary key. Single copies of identical rows are
-- targeted by rowid, since a value predicate would hit every copy.
-- Batch 1 also applies the hand-written edge cases; every batch applies random changes.

-- Edge cases (batch 1 only)
INSERT INTO transactions SELECT 1, TIMESTAMP '2024-01-01 00:00:02', 99 WHERE getvariable('benchmark_batch') = 1;   -- tie with existing peers
INSERT INTO transactions SELECT 1, TIMESTAMP '2024-01-01 00:00:02', 20 WHERE getvariable('benchmark_batch') = 1;   -- identical to existing rows
INSERT INTO transactions SELECT 1, TIMESTAMP '2024-01-01 00:00:05', NULL WHERE getvariable('benchmark_batch') = 1; -- NULL between timestamps
DELETE FROM transactions WHERE getvariable('benchmark_batch') = 1 AND rowid = (      -- one copy of (2,1,20)
    SELECT MIN(rowid) FROM transactions WHERE ts = TIMESTAMP '2024-01-01 00:00:02' AND account_id = 1 AND amount = 20);
DELETE FROM transactions WHERE getvariable('benchmark_batch') = 1
    AND ts = TIMESTAMP '2024-01-01 00:00:02' AND account_id = 1 AND amount = 40;                                -- a middle peer
UPDATE transactions SET amount = NULL WHERE getvariable('benchmark_batch') = 1 AND rowid = (
    SELECT MIN(rowid) FROM transactions WHERE ts = TIMESTAMP '2024-01-01 00:00:08' AND account_id = 2);                -- one copy becomes NULL
UPDATE transactions SET account_id = 1 WHERE getvariable('benchmark_batch') = 1
    AND ts = TIMESTAMP '2024-01-01 00:00:09' AND account_id = 2;                                                -- moves partition
DELETE FROM transactions WHERE getvariable('benchmark_batch') = 1
    AND ts = TIMESTAMP '2024-01-01 00:00:03' AND account_id = 3;                                                -- both identical copies
INSERT INTO transactions SELECT 2, TIMESTAMP '2024-01-01 00:00:10', 1 WHERE getvariable('benchmark_batch') = 1;   -- inserted, then deleted
DELETE FROM transactions WHERE getvariable('benchmark_batch') = 1 AND ts = TIMESTAMP '2024-01-01 00:00:10' AND account_id = 2;

-- Random changes (every batch)
INSERT INTO transactions
SELECT hash(getvariable('benchmark_batch'), i, 'account') % 5,
       TIMESTAMP '2024-01-01' + (100 + hash(getvariable('benchmark_batch'), i, 'id') % 520)::INTEGER * INTERVAL 1 SECOND,
       CASE WHEN hash(getvariable('benchmark_batch'), i, 'null') % 6 = 0 THEN NULL
            ELSE hash(getvariable('benchmark_batch'), i, 'amount') % 7 END
FROM range(0, 30) t(i);

INSERT INTO transactions                                                             -- duplicate existing rows
SELECT * FROM transactions ORDER BY hash(rowid, getvariable('benchmark_batch'), 'dup') LIMIT 10;

DELETE FROM transactions WHERE rowid IN (
    SELECT rowid FROM transactions ORDER BY hash(rowid, getvariable('benchmark_batch'), 'del') LIMIT 25);

UPDATE transactions SET amount = CASE WHEN amount IS NULL THEN 3 WHEN amount % 2 = 0 THEN NULL ELSE amount + 1 END
WHERE rowid IN (
    SELECT rowid FROM transactions ORDER BY hash(rowid, getvariable('benchmark_batch'), 'upd') LIMIT 20);

UPDATE transactions SET account_id = (account_id + 1) % 5 WHERE rowid IN (
    SELECT rowid FROM transactions ORDER BY hash(rowid, getvariable('benchmark_batch'), 'move') LIMIT 5);
