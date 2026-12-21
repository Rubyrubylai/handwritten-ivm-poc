BEGIN TRANSACTION;
-- Seed from old amounts. Rebuild for retractions or overlapping timestamps.
CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account_id, MIN(ts) AS first_ts
    FROM signed_delta
    WHERE w > 0 AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account_id
)
SELECT i.account_id, SUM(m.amount) AS prior_total
FROM incoming i LEFT JOIN mv m USING (account_id)
GROUP BY i.account_id, i.first_ts
HAVING MAX(m.ts) IS NULL OR MAX(m.ts) < i.first_ts;

CREATE TEMP TABLE rebuild_accounts AS
SELECT account_id FROM signed_delta EXCEPT SELECT account_id FROM append_seeds;
DELETE FROM mv WHERE account_id IN (SELECT account_id FROM rebuild_accounts);
INSERT INTO mv
SELECT account_id, ts, amount, SUM(amount) OVER (
    PARTITION BY account_id ORDER BY ts ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
)
FROM transactions WHERE account_id IN (SELECT account_id FROM rebuild_accounts);

INSERT INTO mv
SELECT d.account_id, d.ts, d.amount,
       CASE WHEN s.prior_total IS NULL AND d.local_sum IS NULL THEN NULL
            ELSE COALESCE(s.prior_total, 0) + COALESCE(d.local_sum, 0) END
FROM (
    SELECT account_id, ts, amount, SUM(amount) OVER (
        PARTITION BY account_id ORDER BY ts ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS local_sum
    FROM signed_delta WHERE w > 0 AND account_id IN (SELECT account_id FROM append_seeds)
) d JOIN append_seeds s USING (account_id);

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
