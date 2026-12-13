# Sum
only consider ORDER BY id and fixed start point now (ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)

## Notes
find previous row: lateral join is fater than asof
```
SELECT a.*, COALESCE(o.window_sum, 0) AS old_prefix
FROM added a 
LEFT JOIN LATERAL (
    SELECT m.window_sum FROM mv m
    WHERE m.account = a.account AND a.id >= m.id
    ORDER BY m.id DESC LIMIT 1
) o ON true
```

```
SELECT a.*, COALESCE(o.window_sum, 0) AS old_prefix
FROM added a
ASOF LEFT JOIN mv o ON a.account = o.account AND a.id >= o.id
```
