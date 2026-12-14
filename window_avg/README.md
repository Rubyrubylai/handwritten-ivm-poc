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
