SELECT CASE WHEN NOT EXISTS (
    (SELECT * FROM mv_sum EXCEPT ALL SELECT * FROM mv_sum_query)
    UNION ALL
    (SELECT * FROM mv_sum_query EXCEPT ALL SELECT * FROM mv_sum)
) AND NOT EXISTS (
    (SELECT * FROM mv_sum_state EXCEPT ALL
     SELECT id, account_id, SUM(amount), COUNT(*), COUNT(amount) FROM transactions GROUP BY id, account_id)
    UNION ALL
    (SELECT id, account_id, SUM(amount), COUNT(*), COUNT(amount) FROM transactions GROUP BY id, account_id
     EXCEPT ALL SELECT * FROM mv_sum_state)
) THEN 'PASS' ELSE error('Grouped SUM MV differs from full recomputation') END AS verification;
