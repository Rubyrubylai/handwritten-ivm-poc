-- Full bag equality in BOTH directions, outside refresh timing.
-- Both methods break timestamp ties by id, as recorded in tree_relation.
CREATE TEMP TABLE expected_mv AS
SELECT s.id, s.account_id, s.ts, s.amount,
       SUM(s.amount) OVER (
           ORDER BY r.pos
           ROWS BETWEEN (getvariable('frame_preceding')) PRECEDING AND CURRENT ROW
       ) AS window_total
FROM transactions s JOIN tree_relation r ON s.id = r.id;

SELECT CASE WHEN NOT EXISTS (
    (SELECT * FROM mv EXCEPT ALL SELECT * FROM expected_mv)
    UNION ALL
    (SELECT * FROM expected_mv EXCEPT ALL SELECT * FROM mv)
) AND (SELECT COUNT(*) FROM expected_mv) = (SELECT COUNT(*) FROM transactions)
THEN 'PASS' ELSE error('MV differs from the original window with the saved tie ordering') END;

DROP TABLE expected_mv;
