-- Check both the visible result and internal state outside maintenance timing.
SELECT CASE WHEN NOT EXISTS (
    (SELECT * FROM mv_sum EXCEPT ALL SELECT * FROM mv_sum_query)
    UNION ALL
    (SELECT * FROM mv_sum_query EXCEPT ALL SELECT * FROM mv_sum)
) AND NOT EXISTS (
    (SELECT * FROM mv_sum_state EXCEPT ALL
     SELECT id, account, SUM(amount), COUNT(*) FROM sales GROUP BY id, account)
    UNION ALL
    (SELECT id, account, SUM(amount), COUNT(*) FROM sales GROUP BY id, account
     EXCEPT ALL SELECT * FROM mv_sum_state)
) THEN 'PASS' ELSE error('Grouped SUM MV differs from full recomputation') END AS verification;
