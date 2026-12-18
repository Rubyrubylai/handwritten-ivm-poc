BEGIN TRANSACTION;

-- AVG = SUM / COUNT, running sum and count kept in openivm_mv
CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account_id, MIN(ts) AS first_ts
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account_id -- only new added
), prior AS (
    -- the last row before the inserted ids already holds the running sum and count
    SELECT o.account_id, MAX(o.ts) AS last_ts,
           MAX_BY(o.run_sum, (o.ts, o.id)) AS prior_sum,
           MAX_BY(o.run_count, (o.ts, o.id)) AS prior_count
    FROM openivm_mv o JOIN incoming i USING (account_id)
    GROUP BY o.account_id
)
SELECT i.account_id,
       COALESCE(p.prior_sum, 0) AS prior_sum,
       COALESCE(p.prior_count, 0) AS prior_count
FROM incoming i LEFT JOIN prior p USING (account_id)
WHERE p.last_ts IS NULL OR i.first_ts > p.last_ts; -- need to be the last timestamp (append only)

-- recomputation
CREATE TEMP TABLE rebuild_accounts AS
SELECT account_id FROM signed_delta
EXCEPT
SELECT account_id FROM append_seeds;

CREATE TEMP TABLE rebuilt AS
SELECT id, account_id, ts, amount,
       AVG(amount) OVER w AS window_avg,
       COALESCE(SUM(amount) OVER w, 0) AS run_sum,
       COUNT(amount) OVER w AS run_count
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts)
WINDOW w AS (
    PARTITION BY account_id ORDER BY ts, id
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
);

-- do append: run_sum = prior sum + local sum, run_count = prior count + local count
CREATE TEMP TABLE appended AS
SELECT id, account_id, ts, amount,
       run_sum / NULLIF(run_count, 0) AS window_avg, -- no non-null amount: 0 / NULL = NULL
       run_sum, run_count
FROM (
    SELECT x.id, x.account_id, x.ts, x.amount,
           s.prior_sum + COALESCE(x.local_sum, 0) AS run_sum,
           s.prior_count + x.local_count AS run_count
    FROM (
        SELECT d.id, d.account_id, d.ts, d.amount,
               SUM(d.amount) OVER w AS local_sum,
               COUNT(d.amount) OVER w AS local_count
        FROM signed_delta d
        WHERE d.w > 0 AND d.account_id IN (SELECT account_id FROM append_seeds)
        WINDOW w AS (
            PARTITION BY d.account_id ORDER BY d.ts, d.id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        )
    ) x JOIN append_seeds s USING (account_id)
);

-- write back to mv and openivm_mv
DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);
DELETE FROM openivm_mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv SELECT id, account_id, ts, amount, window_avg FROM rebuilt;
INSERT INTO mv SELECT id, account_id, ts, amount, window_avg FROM appended;
INSERT INTO openivm_mv SELECT id, account_id, ts, run_sum, run_count FROM rebuilt;
INSERT INTO openivm_mv SELECT id, account_id, ts, run_sum, run_count FROM appended;

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE rebuilt;
DROP TABLE appended;
DROP TABLE signed_delta;
COMMIT;
