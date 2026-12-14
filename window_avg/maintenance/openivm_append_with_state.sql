BEGIN TRANSACTION;

-- AVG = SUM / COUNT, running sum and count kept in openivm_mv
CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account, MIN(id) AS first_id
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account -- only new added
), prior AS (
    -- the last row before the inserted ids already holds the running sum and count
    SELECT o.account, MAX(o.id) AS last_id,
           MAX_BY(o.run_sum, o.id) AS prior_sum,
           MAX_BY(o.run_count, o.id) AS prior_count
    FROM openivm_mv o JOIN incoming i USING (account)
    GROUP BY o.account
)
SELECT i.account,
       COALESCE(p.prior_sum, 0) AS prior_sum,
       COALESCE(p.prior_count, 0) AS prior_count
FROM incoming i LEFT JOIN prior p USING (account)
WHERE p.last_id IS NULL OR i.first_id > p.last_id; -- need to be the last id (append only)

-- recomputation
CREATE TEMP TABLE rebuild_accounts AS
SELECT account FROM signed_delta
EXCEPT
SELECT account FROM append_seeds;

CREATE TEMP TABLE rebuilt AS
SELECT id, account, amount,
       AVG(amount) OVER w AS window_avg,
       COALESCE(SUM(amount) OVER w, 0) AS run_sum,
       COUNT(amount) OVER w AS run_count
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts)
WINDOW w AS (
    PARTITION BY account ORDER BY id
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
);

-- do append: run_sum = prior sum + local sum, run_count = prior count + local count
CREATE TEMP TABLE appended AS
SELECT id, account, amount,
       run_sum / NULLIF(run_count, 0) AS window_avg, -- no non-null amount: 0 / NULL = NULL
       run_sum, run_count
FROM (
    SELECT x.id, x.account, x.amount,
           s.prior_sum + COALESCE(x.local_sum, 0) AS run_sum,
           s.prior_count + x.local_count AS run_count
    FROM (
        SELECT d.id, d.account, d.amount,
               SUM(d.amount) OVER w AS local_sum,
               COUNT(d.amount) OVER w AS local_count
        FROM signed_delta d
        WHERE d.w > 0 AND d.account IN (SELECT account FROM append_seeds)
        WINDOW w AS (
            PARTITION BY d.account ORDER BY d.id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        )
    ) x JOIN append_seeds s USING (account)
);

-- write back to mv and openivm_mv
DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);
DELETE FROM openivm_mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv SELECT id, account, amount, window_avg FROM rebuilt;
INSERT INTO mv SELECT id, account, amount, window_avg FROM appended;
INSERT INTO openivm_mv SELECT id, account, run_sum, run_count FROM rebuilt;
INSERT INTO openivm_mv SELECT id, account, run_sum, run_count FROM appended;

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE rebuilt;
DROP TABLE appended;
DROP TABLE signed_delta;
COMMIT;
