BEGIN TRANSACTION;

CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account, MIN(id) AS first_id
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0) -- insert-only batch
    GROUP BY account
), prior AS (
    SELECT m.account, MAX(m.id) AS last_id,
           MAX_BY(m.window_min, m.id) AS prior_min -- the last row of partition
    FROM mv m JOIN incoming i USING (account)
    GROUP BY m.account
)
SELECT i.account, p.prior_min
FROM incoming i LEFT JOIN prior p USING (account)
WHERE p.last_id IS NULL OR i.first_id > p.last_id;

-- Fallback: recompute every other touched account
CREATE TEMP TABLE rebuild_accounts AS
SELECT account FROM signed_delta
EXCEPT
SELECT account FROM append_seeds;

DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       MIN(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_min
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

-- append
INSERT INTO mv
WITH suffix AS (
    SELECT d.id, d.account, d.amount,
           MIN(d.amount) OVER (
               PARTITION BY d.account ORDER BY d.id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS local_min
    FROM signed_delta d JOIN append_seeds s USING (account)
    WHERE d.w > 0
)
-- compare current min and previous min
SELECT x.id, x.account, x.amount,
       CASE WHEN s.prior_min IS NULL THEN x.local_min
            WHEN x.local_min IS NULL THEN s.prior_min
            ELSE LEAST(s.prior_min, x.local_min) END AS window_min
FROM suffix x JOIN append_seeds s USING (account);

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
