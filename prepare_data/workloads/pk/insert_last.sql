-- Append after the latest transaction of existing accounts (append-only case).
-- Cycle through accounts in a hashed order; the k-th row for an account lands
-- k seconds after that account's current latest timestamp.
-- New rows take fresh IDs from next_id (set once by run.py), so deleted IDs are never reused.
CREATE TEMP TABLE incoming AS
WITH tails AS (
    SELECT ROW_NUMBER() OVER (ORDER BY hash(account_id, getvariable('benchmark_batch'), 'append'), account_id) - 1 AS slot,
           account_id, MAX(ts) AS ts
    FROM transactions GROUP BY account_id
)
SELECT i, account_id,
       ts + (i // (SELECT COUNT(*) FROM tails) + 1) * INTERVAL 1 SECOND AS ts,
       CAST(hash(i, getvariable('benchmark_batch'), 'amount') % 2001 AS BIGINT) - 1000 AS amount
FROM range(getvariable('operation_count')) r(i)
JOIN tails ON slot = i % (SELECT COUNT(*) FROM tails)
ORDER BY i;

INSERT INTO transactions
SELECT getvariable('next_id') + i, account_id, ts, amount FROM incoming ORDER BY i;
SET VARIABLE next_id = getvariable('next_id') + getvariable('operation_count');
DROP TABLE incoming;
