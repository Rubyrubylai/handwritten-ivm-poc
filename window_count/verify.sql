-- Verify the visible mv outside maintenance timing, without assuming id is unique.
-- Rows sharing (account, id) are peers and SQL leaves their order unspecified, so mv is
-- checked against every valid order rather than against one recomputation:
--   1. mv holds exactly the source rows (bag equality on id, account, amount)
--   2. per peer group, with p = non-NULL rows of the account before this id and
--      k = non-NULL rows in the group: non-NULL rows take p+1 .. p+k once each and
--      NULL rows lie in [p, p+k]. These hold exactly for the counts of some peer order.
-- With unique ids this is the same as comparing against the original window query.
CREATE TEMP TABLE expected_groups AS
WITH g AS (
    SELECT account, id, COUNT(amount) AS k
    FROM sales GROUP BY account, id
)
SELECT account, id, k,
       COALESCE(SUM(k) OVER (PARTITION BY account ORDER BY id
                ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS p
FROM g;

SELECT CASE WHEN NOT EXISTS (
    (SELECT id, account, amount FROM mv EXCEPT ALL SELECT id, account, amount FROM sales)
    UNION ALL
    (SELECT id, account, amount FROM sales EXCEPT ALL SELECT id, account, amount FROM mv)
) AND NOT EXISTS (
    SELECT 1
    FROM mv m JOIN expected_groups e USING (account, id)
    GROUP BY m.account, m.id, e.k, e.p
    HAVING COUNT(DISTINCT m.window_count) FILTER (WHERE m.amount IS NOT NULL) <> e.k
        OR COUNT(*) FILTER (WHERE m.amount IS NOT NULL) <> e.k
        OR MIN(m.window_count) FILTER (WHERE m.amount IS NOT NULL) <> e.p + 1
        OR MAX(m.window_count) FILTER (WHERE m.amount IS NOT NULL) <> e.p + e.k
        OR NOT COALESCE(BOOL_AND(m.window_count BETWEEN e.p AND e.p + e.k)
                        FILTER (WHERE m.amount IS NULL), true)
) THEN 'PASS' ELSE error('MV is not a valid window count for any order of tied ids') END AS verification;

DROP TABLE expected_groups;
