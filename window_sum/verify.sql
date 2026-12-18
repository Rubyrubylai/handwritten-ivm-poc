-- Check the original rows, including duplicate counts and the PK when present.
-- The output order within a timestamp may differ from a fresh execution.
CREATE TEMP TABLE sum_groups AS
WITH groups_by_ts AS (
    SELECT account_id, ts, COUNT(*) AS n, SUM(amount) AS subtotal
    FROM transactions GROUP BY account_id, ts
)
SELECT account_id, ts, n,
       SUM(subtotal) OVER (PARTITION BY account_id ORDER BY ts
           ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prior_total,
       SUM(subtotal) OVER (PARTITION BY account_id ORDER BY ts
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS final_total
FROM groups_by_ts;

-- Each non-NULL amount must take the running total from src to dst.
-- A legal peer order is an Euler trail from the prior total to the final one.
CREATE TEMP TABLE sum_peers AS
SELECT account_id, ts, amount, window_sum - amount AS src, window_sum AS dst,
       prior_total, final_total
FROM mv JOIN sum_groups USING (account_id, ts)
WHERE n > 1;

WITH RECURSIVE edges AS (
    SELECT account_id, ts, src, dst FROM sum_peers WHERE amount IS NOT NULL
), reachable(account_id, ts, total) AS (
    SELECT account_id, ts, COALESCE(prior_total, 0) FROM sum_groups WHERE n > 1
    UNION
    SELECT e.account_id, e.ts, e.dst
    FROM reachable r JOIN edges e ON e.account_id = r.account_id AND e.ts = r.ts AND e.src = r.total
), balance AS (
    -- Add a return edge from the end to the start. In/out counts must match.
    SELECT account_id, ts, src AS total, 1 AS weight FROM edges
    UNION ALL SELECT account_id, ts, dst, -1 FROM edges
    UNION ALL SELECT account_id, ts, COALESCE(final_total, 0), 1 FROM sum_groups WHERE n > 1
    UNION ALL SELECT account_id, ts, COALESCE(prior_total, 0), -1 FROM sum_groups WHERE n > 1
)
SELECT CASE
    WHEN EXISTS (
        (SELECT * EXCLUDE (window_sum) FROM mv EXCEPT ALL SELECT * FROM transactions)
        UNION ALL
        (SELECT * FROM transactions EXCEPT ALL SELECT * EXCLUDE (window_sum) FROM mv)
    ) THEN error('Running SUM input rows differ')
    WHEN EXISTS (
        SELECT 1 FROM mv JOIN sum_groups USING (account_id, ts)
        WHERE n = 1 AND window_sum IS DISTINCT FROM final_total
    ) THEN error('Incorrect running SUM at a unique timestamp')
    WHEN EXISTS (
        -- NULL amounts leave the total unchanged. They may precede the first
        -- non-NULL only with a NULL result, or follow a real numeric prefix.
        SELECT 1 FROM sum_peers p
        WHERE (amount IS NOT NULL AND dst IS NULL)
           OR (amount IS NULL AND dst IS DISTINCT FROM prior_total AND NOT EXISTS (
               SELECT 1 FROM edges e WHERE e.account_id = p.account_id AND e.ts = p.ts AND e.dst = p.dst
           ))
    ) THEN error('Invalid NULL in running SUM')
    WHEN EXISTS (
        SELECT 1 FROM balance GROUP BY account_id, ts, total HAVING SUM(weight) <> 0
    ) OR EXISTS (
        SELECT 1 FROM edges e ANTI JOIN reachable r
            ON e.account_id = r.account_id AND e.ts = r.ts AND e.src = r.total
    ) THEN error('No valid peer order for running SUM')
    ELSE 'PASS' END AS verification;

DROP TABLE sum_peers;
DROP TABLE sum_groups;
