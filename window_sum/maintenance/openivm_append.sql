BEGIN TRANSACTION;

CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account, MIN(id) AS first_id
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account -- only new added
), prior AS (
    SELECT m.account, MAX(m.id) AS last_id,
           MAX_BY(m.window_sum, m.id) AS prior_total -- return total that id is max
    FROM mv m JOIN incoming i USING (account)
    GROUP BY m.account
)
SELECT i.account, p.prior_total -- NULL: no row before, or only NULL amounts
FROM incoming i LEFT JOIN prior p USING (account)
WHERE p.last_id IS NULL OR i.first_id > p.last_id; -- because it is ORDER BY id

-- recomputation
CREATE TEMP TABLE rebuild_accounts AS
SELECT account FROM signed_delta
EXCEPT
SELECT account FROM append_seeds;

DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_sum
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

-- do append
INSERT INTO mv
SELECT x.id, x.account, x.amount,
       -- NULL handling: SUM is NULL only when every amount so far is NULL
       CASE WHEN s.prior_total IS NULL THEN x.local_sum
            WHEN x.local_sum IS NULL THEN s.prior_total
            ELSE s.prior_total + x.local_sum END AS window_sum
FROM (
    SELECT d.id, d.account, d.amount,
           SUM(d.amount) OVER (
               PARTITION BY d.account ORDER BY d.id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS local_sum
    FROM signed_delta d
    WHERE d.w > 0 AND d.account IN (SELECT account FROM append_seeds)
) x JOIN append_seeds s USING (account);

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
