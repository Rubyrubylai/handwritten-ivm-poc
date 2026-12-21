-- Append after the latest transaction of existing accounts (append-only case).
-- Cycle through accounts in a hashed order; the k-th row for an account lands
-- k seconds after that account's current latest timestamp.
-- No identity column.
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
SELECT account_id, ts, amount FROM incoming ORDER BY i;
DROP TABLE incoming;
