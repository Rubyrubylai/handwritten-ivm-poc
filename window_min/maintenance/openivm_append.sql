BEGIN TRANSACTION;

CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account_id, MIN(ts) AS first_ts
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0) -- insert-only batch
    GROUP BY account_id
), prior AS (
    SELECT m.account_id, MAX(m.ts) AS last_ts,
           MAX_BY(m.window_min, (m.ts, m.id)) AS prior_min -- the last row of partition
    FROM mv m JOIN incoming i USING (account_id)
    GROUP BY m.account_id
)
SELECT i.account_id, p.prior_min
FROM incoming i LEFT JOIN prior p USING (account_id)
WHERE p.last_ts IS NULL OR i.first_ts > p.last_ts;

-- Fallback: recompute every other touched account_id
CREATE TEMP TABLE rebuild_accounts AS
SELECT account_id FROM signed_delta
EXCEPT
SELECT account_id FROM append_seeds;

DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account_id, ts, amount,
       MIN(amount) OVER (
           PARTITION BY account_id ORDER BY ts, id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_min
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

-- append
INSERT INTO mv
WITH suffix AS (
    SELECT d.id, d.account_id, d.ts, d.amount,
           MIN(d.amount) OVER (
               PARTITION BY d.account_id ORDER BY d.ts, d.id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS local_min
    FROM signed_delta d JOIN append_seeds s USING (account_id)
    WHERE d.w > 0
)
-- compare current min and previous min
SELECT x.id, x.account_id, x.ts, x.amount,
       CASE WHEN s.prior_min IS NULL THEN x.local_min
            WHEN x.local_min IS NULL THEN s.prior_min
            ELSE LEAST(s.prior_min, x.local_min) END AS window_min
FROM suffix x JOIN append_seeds s USING (account_id);

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
