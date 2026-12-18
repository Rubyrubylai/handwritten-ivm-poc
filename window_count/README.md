# Count
only consider ORDER BY ts, id and fixed start point now (ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)

## Thoughts
- condition1: insert into arbitrary postition (delta +1)
  - if the inserted amount is not NULL, rows after it ((ts, id) follows the inserted row) need to be updated
  - inserted row: previous row's count + 1

- condition2: delete from arbitrary position (delta -1)
  - if the deleted amount is not NULL: rows after it ((ts, id) follows the deleted row) need to be updated

- all values in the frame are NULL -> returns 0

## Result

Historical timings with the previous schema.

| Method            | Batch2 (ms) | Batch3 (ms) |
|-------------------|------------:|------------:|
| affected_update   |      13.870 |      15.744 |
| full_recompute    |     281.520 |     277.468 |
| openivm_append    |      13.169 |      14.143 |
| openivm_recompute |      30.608 |      34.279 |
