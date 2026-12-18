# Max
only consider ORDER BY ts, id and fixed start point now (ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)

## Thoughts
- condition1: insert into arbitrary postition (delta +1)
  - if insert value > next value or next value is NULL -> recompute the whole partition or update the value (where value < insert value or value is NULL and (ts, id) follows the inserted row) to insert value
  - else -> only insert the inserted row
    - calculate inserted row -> max(insert value, prev value) if has prev value, else insert value

- condition2: delete from arbitrary position (delta -1)
  - if delete value > prev value -> recompute the whole partition or update the value (where value == delete value and (ts, id) follows the deleted row) to max(prev, max in (deleted position, current position])
  - else -> only remove the deleted row

- how to calculate max in (deleted position, current position] efficiently?
  - window function: MAX(amount) OVER (ORDER BY ts, id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
  - recursive CTE -> one join per row, may be slow

## Result

Historical timings with the previous schema.

```
run.py --tpcdi --sf 3 --repeats 5
```

| Method                | Batch2 (ms) | Batch3 (ms) |
|-----------------------|------------:|------------:|
| affected_rebuild      |      95.121 |      94.780 |
| affected_update       |      92.007 |      94.594 |
| conditional_recompute |      28.588 |      30.483 |
| full_recompute        |     382.191 |     403.010 |
| openivm_append        |      14.207 |      16.816 |
| partial_recompute     |      38.239 |      44.416 |
