# Count
only consider ORDER BY id and fixed start point now (ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)

- AVG = SUM / COUNT
- all values in the frame are NULL 
  -> SUM is NULL, COUNT is 0
  -> AVG is NULL

## Thoughts
- condition1: insert into arbitrary postition (delta +1)
  - if the inserted amount is not NULL, rows after it (id > insert id) need to be updated
  - inserted row: previous row's sum + the inserted amount, count + 1

- condition2: delete from arbitrary position (delta -1)
  - if the deleted amount is not NULL: rows after it (id > delete id) need to be updated

## Result

| Method                    | Batch2 (ms) | Batch3 (ms) |
|---------------------------|------------:|------------:|
| affected_update           |      28.124 |      34.735 |
| full_recompute            |     438.813 |     446.465 |
| openivm_append            |      17.782 |      14.322 |
| openivm_append_with_state |      17.181 |      37.117 |
| openivm_recompute         |      41.732 |      44.846 |
