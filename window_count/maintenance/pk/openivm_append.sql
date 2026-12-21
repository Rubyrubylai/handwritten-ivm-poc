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
           MAX(m.window_count) AS prior_count -- count at the last row
    FROM mv m JOIN incoming i USING (account_id)
    GROUP BY m.account_id
)
SELECT i.account_id, COALESCE(p.prior_count, 0) AS prior_count
FROM incoming i LEFT JOIN prior p USING (account_id)
WHERE p.last_ts IS NULL OR i.first_ts > p.last_ts; -- because it is ORDER BY ts, id

-- recomputation
CREATE TEMP TABLE rebuild_accounts AS
SELECT account_id FROM signed_delta
EXCEPT
SELECT account_id FROM append_seeds;

DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account_id, ts, amount,
       COUNT(amount) OVER (
           PARTITION BY account_id ORDER BY ts, id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_count
FROM transactions
WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

-- do append
INSERT INTO mv
SELECT d.id, d.account_id, d.ts, d.amount,
       s.prior_count + COUNT(d.amount) OVER (
           PARTITION BY d.account_id ORDER BY d.ts, d.id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_count
FROM signed_delta d JOIN append_seeds s USING (account_id)
WHERE d.w > 0;

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
