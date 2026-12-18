BEGIN TRANSACTION;

-- AVG = SUM / COUNT
CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account_id, MIN(ts) AS first_ts
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account_id -- only new added
), prior AS (
    SELECT m.account_id, MAX(m.ts) AS last_ts,
           SUM(m.amount) AS prior_sum,
           COUNT(m.amount) AS prior_count
    FROM mv m JOIN incoming i USING (account_id) -- previous values of the inserted ids
    GROUP BY m.account_id
)
SELECT i.account_id, p.prior_sum, COALESCE(p.prior_count, 0) AS prior_count
FROM incoming i LEFT JOIN prior p USING (account_id)
WHERE p.last_ts IS NULL OR i.first_ts > p.last_ts; -- need to be the last timestamp (append only)

-- recomputation
CREATE TEMP TABLE rebuild_accounts AS
SELECT account_id FROM signed_delta
EXCEPT
SELECT account_id FROM append_seeds;

DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account_id, ts, amount,
       AVG(amount) OVER (
           PARTITION BY account_id ORDER BY ts, id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_avg
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

-- do append: (prior sum + local sum) / (prior count + local count)
INSERT INTO mv
SELECT x.id, x.account_id, x.ts, x.amount,
       (COALESCE(s.prior_sum, 0) + COALESCE(x.local_sum, 0))
           / NULLIF(s.prior_count + x.local_count, 0) AS window_avg -- 0 / NULL = NULL
FROM (
    -- calculate avg in delta
    SELECT d.id, d.account_id, d.ts, d.amount,
           SUM(d.amount) OVER w AS local_sum,
           COUNT(d.amount) OVER w AS local_count
    FROM signed_delta d
    WHERE d.w > 0 AND d.account_id IN (SELECT account_id FROM append_seeds)
    WINDOW w AS (
        PARTITION BY d.account_id ORDER BY d.ts, d.id
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    )
) x JOIN append_seeds s USING (account_id);

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
