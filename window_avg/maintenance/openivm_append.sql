BEGIN TRANSACTION;

-- AVG = SUM / COUNT
CREATE TEMP TABLE append_seeds AS
WITH incoming AS (
    SELECT account, MIN(id) AS first_id
    FROM signed_delta
    WHERE w > 0
      AND NOT EXISTS (SELECT 1 FROM signed_delta WHERE w < 0)
    GROUP BY account -- only new added
), prior AS (
    SELECT m.account, MAX(m.id) AS last_id,
           SUM(m.amount) AS prior_sum,
           COUNT(m.amount) AS prior_count
    FROM mv m JOIN incoming i USING (account) -- previous values of the inserted ids
    GROUP BY m.account
)
SELECT i.account, p.prior_sum, COALESCE(p.prior_count, 0) AS prior_count
FROM incoming i LEFT JOIN prior p USING (account)
WHERE p.last_id IS NULL OR i.first_id > p.last_id; -- need to be the last id (append only)

-- recomputation
CREATE TEMP TABLE rebuild_accounts AS
SELECT account FROM signed_delta
EXCEPT
SELECT account FROM append_seeds;

DELETE FROM mv WHERE account IN (SELECT account FROM rebuild_accounts);

INSERT INTO mv
SELECT id, account, amount,
       AVG(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS window_avg
FROM sales
WHERE account IN (SELECT account FROM rebuild_accounts);

-- do append: (prior sum + local sum) / (prior count + local count)
INSERT INTO mv
SELECT x.id, x.account, x.amount,
       (COALESCE(s.prior_sum, 0) + COALESCE(x.local_sum, 0))
           / NULLIF(s.prior_count + x.local_count, 0) AS window_avg -- 0 / NULL = NULL
FROM (
    -- calculate avg in delta
    SELECT d.id, d.account, d.amount,
           SUM(d.amount) OVER w AS local_sum,
           COUNT(d.amount) OVER w AS local_count
    FROM signed_delta d
    WHERE d.w > 0 AND d.account IN (SELECT account FROM append_seeds)
    WINDOW w AS (
        PARTITION BY d.account ORDER BY d.id
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    )
) x JOIN append_seeds s USING (account);

DROP TABLE append_seeds;
DROP TABLE rebuild_accounts;
DROP TABLE signed_delta;
COMMIT;
