-- Sample existing transactions and insert just before them in event time.
-- Cycle through the anchors when the batch is larger than the current table.
-- No identity column: rowid only picks the anchor rows.
CREATE TEMP TABLE incoming AS
WITH sampled AS (
    SELECT rowid AS rid, account_id, ts FROM transactions
    ORDER BY hash(rowid, getvariable('benchmark_batch'), 'anchor'), rowid
    LIMIT (getvariable('operation_count'))
), anchors AS (
    SELECT ROW_NUMBER() OVER (ORDER BY rid) - 1 AS slot,
           account_id, ts
    FROM sampled
)
SELECT i, account_id, ts - (i + 1) * INTERVAL 1 MICROSECOND AS ts,
       CAST(hash(i, getvariable('benchmark_batch'), 'amount') % 2001 AS BIGINT) - 1000 AS amount
FROM range(getvariable('operation_count')) r(i)
JOIN anchors ON slot = i % (SELECT COUNT(*) FROM anchors)
ORDER BY i;

INSERT INTO transactions
SELECT account_id, ts, amount FROM incoming ORDER BY i;
DROP TABLE incoming;
