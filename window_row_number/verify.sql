CREATE TEMP TABLE ranked AS
SELECT account, id, window_row_number,
       DENSE_RANK() OVER (PARTITION BY account ORDER BY amount NULLS LAST) AS ar
FROM mv;

CREATE TEMP TABLE blocks AS
WITH b AS (
    SELECT account, id, ar, COUNT(*) AS k FROM ranked GROUP BY account, id, ar
)
SELECT b.account, b.id, b.ar, b.k,
       COALESCE((SELECT SUM(x.k) FROM b x
                 WHERE x.account = b.account AND x.id < b.id AND x.ar <= b.ar), 0) AS c,
       COALESCE((SELECT SUM(x.k) FROM b x
                 WHERE x.account = b.account AND x.id = b.id AND x.ar < b.ar), 0) AS m
FROM b;

SELECT CASE WHEN NOT EXISTS (
    (SELECT id, account, amount FROM mv EXCEPT ALL SELECT id, account, amount FROM sales)
    UNION ALL
    (SELECT id, account, amount FROM sales EXCEPT ALL SELECT id, account, amount FROM mv)
) AND NOT EXISTS (
    SELECT 1
    FROM ranked r JOIN blocks b USING (account, id, ar)
    GROUP BY b.account, b.id, b.ar, b.k, b.c, b.m
    HAVING COUNT(DISTINCT r.window_row_number) <> b.k
        OR MIN(r.window_row_number) - 1 - b.c < 0
        OR MAX(r.window_row_number) - 1 - b.c > b.m + b.k - 1
) THEN 'PASS' ELSE error('MV is not a valid window row_number for any order of tied ids') END AS verification;

DROP TABLE blocks;
DROP TABLE ranked;
