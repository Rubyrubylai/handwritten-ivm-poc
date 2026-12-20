# Sum
only consider ORDER BY id and fixed start point now (ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)

## Thoughts
- condition1: insert into arbitrary postition (delta +1)
  - all rows after the inserted row need to be updated (where id > insert id)
  - inserted rows: previous row's window_sum + new row's value

- condition2: delete from arbitrary position (delta -1)
  - all rows after the deleted row need to be updated (where id > delete id)

## Notes
find previous row: lateral join is fater than asof

```
SELECT a.*, COALESCE(o.window_sum, 0) AS old_prefix
FROM added a
LEFT JOIN LATERAL (
    SELECT m.window_sum FROM mv m
    WHERE m.account_id = a.account_id AND a.ts >= m.ts
    ORDER BY m.ts DESC LIMIT 1
) o ON true
```

```
SELECT a.*, COALESCE(o.window_sum, 0) AS old_prefix
FROM added a
ASOF LEFT JOIN mv o ON a.account_id = o.account_id AND a.ts >= o.ts
```


## How to deal with tie?

| ts | amount | ROWS | RANGE |
|---|---:|---:|---:|
| 1 | 10 | 10 | 10 |
| 2 | 20 | 30 | 60 |
| 2 | 30 | 60 | 60 |

-> now insert (2, 40)
-> append to the end of the tie group

### ROWS

| ts | amount | running_sum |
|---|---:|---:|
| 1 | 10 | 10 |
| 2 | 20 | 30 |
| 2 | 30 | 60 |
| 2 | 40 | **100** |

### RANGE

| ts | amount | running_sum |
|---|---:|---:|
| 1 | 10 | 10 |
| 2 | 20 | **100** |
| 2 | 30 | **100** |
| 2 | 40 | **100** |

## How to deal with NULL?
ignore NULL. but if there's no value yet, it will be NULL

| ts | amount | running_sum |
|---|---:|---:|
| 1 | NULL | NULL |
| 2 | NULL | NULL |
| 3 | 10 | 10 |
| 4 | NULL | 10 |
| 5 | 20 | 30 |
