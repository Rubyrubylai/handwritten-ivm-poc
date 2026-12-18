BEGIN TRANSACTION;

CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account_id, MIN(ts) AS first_ts
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account_id -- only new added
), prior AS (
    SELECT m.account_id, MAX(m.ts) AS last_ts,
           SUM(m.amount) AS prior_total -- the last timestamp may have multiple rows
    FROM mv m JOIN incoming i USING (account_id)
    GROUP BY m.account_id
)
SELECT i.account_id, p.prior_total -- NULL: no row before, or only NULL amounts
FROM incoming i LEFT JOIN prior p USING (account_id)
WHERE p.last_ts IS NULL OR i.first_ts > p.last_ts; -- because it is ORDER BY ts

-- recomputation
CREATE TEMP TABLE rebuild_accounts AS
SELECT account_id FROM signed_delta
EXCEPT
SELECT account_id FROM append_seeds;

DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account_id, ts, amount,
       SUM(amount) OVER (
           PARTITION BY account_id ORDER BY ts
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_sum
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

-- do append
INSERT INTO mv
SELECT x.id, x.account_id, x.ts, x.amount,
       -- NULL handling: SUM is NULL only when every amount so far is NULL
       CASE WHEN s.prior_total IS NULL THEN x.local_sum
            WHEN x.local_sum IS NULL THEN s.prior_total
            ELSE s.prior_total + x.local_sum END AS window_sum
FROM (
    SELECT d.id, d.account_id, d.ts, d.amount,
           SUM(d.amount) OVER (
               PARTITION BY d.account_id ORDER BY d.ts
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS local_sum
    FROM signed_delta d
    WHERE d.w > 0 AND d.account_id IN (SELECT account_id FROM append_seeds)
) x JOIN append_seeds s USING (account_id);

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
