-- Changes for a table without a primary key. Single copies of identical rows are
-- targeted by rowid, since a value predicate would hit every copy.
-- Batch 1 also applies the hand-written edge cases; every batch applies random changes.

-- Edge cases (batch 1 only)
INSERT INTO sales SELECT 2, 1, 99 WHERE getvariable('benchmark_batch') = 1;   -- tie with existing peers
INSERT INTO sales SELECT 2, 1, 20 WHERE getvariable('benchmark_batch') = 1;   -- identical to existing rows
INSERT INTO sales SELECT 5, 1, NULL WHERE getvariable('benchmark_batch') = 1; -- NULL between timestamps
DELETE FROM sales WHERE getvariable('benchmark_batch') = 1 AND rowid = (      -- one copy of (2,1,20)
    SELECT MIN(rowid) FROM sales WHERE ts = 2 AND account = 1 AND amount = 20);
DELETE FROM sales WHERE getvariable('benchmark_batch') = 1
    AND ts = 2 AND account = 1 AND amount = 40;                                -- a middle peer
UPDATE sales SET amount = NULL WHERE getvariable('benchmark_batch') = 1 AND rowid = (
    SELECT MIN(rowid) FROM sales WHERE ts = 8 AND account = 2);                -- one copy becomes NULL
UPDATE sales SET account = 1 WHERE getvariable('benchmark_batch') = 1
    AND ts = 9 AND account = 2;                                                -- moves partition
DELETE FROM sales WHERE getvariable('benchmark_batch') = 1
    AND ts = 3 AND account = 3;                                                -- both identical copies
INSERT INTO sales SELECT 10, 2, 1 WHERE getvariable('benchmark_batch') = 1;   -- inserted, then deleted
DELETE FROM sales WHERE getvariable('benchmark_batch') = 1 AND ts = 10 AND account = 2;

-- Random changes (every batch)
INSERT INTO sales
SELECT 100 + hash(getvariable('benchmark_batch'), i, 'id') % 520,
       hash(getvariable('benchmark_batch'), i, 'account') % 5,
       CASE WHEN hash(getvariable('benchmark_batch'), i, 'null') % 6 = 0 THEN NULL
            ELSE hash(getvariable('benchmark_batch'), i, 'amount') % 7 END
FROM range(0, 30) t(i);

INSERT INTO sales                                                             -- duplicate existing rows
SELECT * FROM sales ORDER BY hash(rowid, getvariable('benchmark_batch'), 'dup') LIMIT 10;

DELETE FROM sales WHERE rowid IN (
    SELECT rowid FROM sales ORDER BY hash(rowid, getvariable('benchmark_batch'), 'del') LIMIT 25);

UPDATE sales SET amount = CASE WHEN amount IS NULL THEN 3 WHEN amount % 2 = 0 THEN NULL ELSE amount + 1 END
WHERE rowid IN (
    SELECT rowid FROM sales ORDER BY hash(rowid, getvariable('benchmark_batch'), 'upd') LIMIT 20);

UPDATE sales SET account = (account + 1) % 5 WHERE rowid IN (
    SELECT rowid FROM sales ORDER BY hash(rowid, getvariable('benchmark_batch'), 'move') LIMIT 5);
