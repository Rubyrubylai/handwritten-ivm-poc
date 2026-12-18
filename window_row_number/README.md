# Row_number

- ROW_NUMBER()
  - equivalent to COUNT(*) OVER (... ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)

- ROW_NUMBER(ORDER BY amount, ts, id) OVER (PARTITION BY account_id ORDER BY ts, id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
  -> count the number of rows with amount <= current row's amount, ordered by (ts, id).

| ts | account_id | amount | window_row_number |
|---|---|---|---|
| 1 | 1 | 10 | 1 |
| 2 | 1 | 60 | 2 |
| 2 | 1 | 40 | 2 |
| 2 | 1 | 50 | 3 |
| 6 | 1 | 30 | 2 |
| 7 | 2 | 20 | 1 |
| 8 | 2 | 20 | 2 |

-> insert (3,1,25)

| ts | account_id | amount | window_row_number |
|---|---|---|---|
| 1 | 1 | 10 | 1 |
| 2 | 1 | 60 | 2 |
| 2 | 1 | 40 | 2 |
| 2 | 1 | 50 | 3 |
| 3 | 1 | 25 | 2 |
| 6 | 1 | 30 | 3 |
| 7 | 2 | 20 | 1 |
| 8 | 2 | 20 | 2 |

I think there is no way to calculate it based on previous row.
You need to know how many row's amount <= current row's amount.
-> always recalcuate the row_number for the rows which are after the inserted rows

| ts | account_id | amount | window_row_number |
|---|---|---|---|
| 1 | 1 | 10 | 1 | 
| 2 | 1 | 60 | 2 |
| 2 | 1 | 40 | 2 |
| 2 | 1 | 50 | 3 | -> insert (2, 1) -> affect (3, 1), (6, 1), not affect previous (2, 1) but only insert new row
| 3 | 1 | 25 | 2 |
| 6 | 1 | 30 | 3 |
| 7 | 2 | 20 | 1 |
| 8 | 2 | 20 | 2 |

-> we can calculate the total row count that is before it self

## Result

Historical timings with the previous schema.

| Method            | Batch2 (ms) | Batch3 (ms) |
|-------------------|------------:|------------:|
| affected_update   |      41.950 |      44.343 |
| full_recompute    |     719.040 |     761.677 |
| openivm_append    |      21.257 |      26.289 |
| openivm_recompute |      48.830 |      58.248 |
