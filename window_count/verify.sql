-- (ts, id) totally orders each partition, even for equal timestamps.
-- Verify full bag equality in BOTH directions, outside maintenance timing.
SELECT CASE WHEN NOT EXISTS (
    (SELECT * FROM mv EXCEPT ALL SELECT * FROM mv_query)
    UNION ALL
    (SELECT * FROM mv_query EXCEPT ALL SELECT * FROM mv)
) THEN 'PASS' ELSE error('MV differs from the original window query') END AS verification;
