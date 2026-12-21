-- Sample existing transactions and insert just before them in event time.
-- Cycle through the anchors when the batch is larger than the current table.
-- New rows take fresh IDs from next_id (set once by run.py), so deleted IDs are never reused.
CREATE TEMP TABLE incoming AS
WITH sampled AS (
    SELECT id, account_id, ts FROM transactions
    ORDER BY hash(id, getvariable('benchmark_batch'), 'anchor'), id
    LIMIT (getvariable('operation_count'))
), anchors AS (
    SELECT ROW_NUMBER() OVER (ORDER BY id) - 1 AS slot,
           account_id, ts
    FROM sampled
)
SELECT i, account_id, ts - (i + 1) * INTERVAL 1 MICROSECOND AS ts,
       CAST(hash(i, getvariable('benchmark_batch'), 'amount') % 2001 AS BIGINT) - 1000 AS amount
FROM range(getvariable('operation_count')) r(i)
JOIN anchors ON slot = i % (SELECT COUNT(*) FROM anchors)
ORDER BY i;

INSERT INTO transactions
SELECT getvariable('next_id') + i, account_id, ts, amount FROM incoming ORDER BY i;
SET VARIABLE next_id = getvariable('next_id') + getvariable('operation_count');
DROP TABLE incoming;
