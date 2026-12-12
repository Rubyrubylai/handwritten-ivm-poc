-- Full bag equality in BOTH directions, outside refresh timing.
-- Use the saved ordering to compare the same allowed choice for equal ts.
-- TODO: need to deal with tie
CREATE TEMP TABLE expected_mv AS
SELECT s.id, s.ts, s.amount,
       SUM(s.amount) OVER (
           ORDER BY r.pos
           ROWS BETWEEN (getvariable('frame_preceding')) PRECEDING AND CURRENT ROW
       ) AS window_total
FROM sales s JOIN tree_relation r ON s.id = r.id;

SELECT CASE WHEN NOT EXISTS (
    (SELECT * FROM mv EXCEPT ALL SELECT * FROM expected_mv)
    UNION ALL
    (SELECT * FROM expected_mv EXCEPT ALL SELECT * FROM mv)
) AND (SELECT COUNT(*) FROM expected_mv) = (SELECT COUNT(*) FROM sales)
THEN 'PASS' ELSE error('MV differs from the original window with the saved tie ordering') END;

DROP TABLE expected_mv;
