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

## Result

RUN TPC-DI with scale factor=50

```bash
python3 run.py --query window_sum --data tpcdi --sf 50 --key <pk|no-pk> --workload <workload> --changes 5 --batches 5 --repeats 3
```

Each cell is the median maintenance time (ms) over 3 repeats. Batches are cumulative: batch k runs on the result of batches 1..k-1.

### primary / unique key

#### insert_arbitrary

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 21.913 | 18.037 | 16.142 | 18.755 | 16.433 |
| affected_update_incremental | 19.559 | 15.839 | 15.194 | 16.046 | 15.106 |
| affected_update_insert_update | 23.433 | 14.651 | 16.449 | 14.773 | 17.413 |
| affected_update_prefix_asof | 44.582 | 44.394 | 53.633 | 43.191 | 39.889 |
| affected_update_range_join | 51.079 | 48.216 | 44.287 | 43.811 | 43.365 |
| full_recompute | 460.306 | 466.956 | 527.935 | 472.861 | 462.604 |
| openivm_append | 34.044 | 28.014 | 25.909 | 26.724 | 27.360 |
| openivm_recompute | 29.327 | 16.361 | 15.095 | 16.723 | 15.806 |

#### insert_last

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 17.944 | 15.453 | 13.663 | 14.081 | 11.416 |
| affected_update_incremental | 32.215 | 13.998 | 12.477 | 13.295 | 11.680 |
| affected_update_insert_update | 8.445 | 10.290 | 8.923 | 10.270 | 7.739 |
| affected_update_prefix_asof | 26.786 | 32.789 | 27.874 | 30.679 | 24.042 |
| affected_update_range_join | 43.054 | 31.936 | 27.156 | 29.824 | 23.332 |
| full_recompute | 425.972 | 414.897 | 411.247 | 437.444 | 420.913 |
| openivm_append | 22.286 | 10.798 | 10.042 | 11.008 | 9.271 |
| openivm_recompute | 10.757 | 14.969 | 12.448 | 13.911 | 9.704 |

#### update

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 34.650 | 16.019 | 17.456 | 15.692 | 15.750 |
| affected_update_incremental | 54.829 | 21.452 | 23.953 | 21.685 | 25.984 |
| affected_update_insert_update | 20.778 | 14.369 | 16.045 | 14.775 | 14.728 |
| affected_update_prefix_asof | 51.621 | 45.501 | 51.893 | 45.677 | 46.767 |
| affected_update_range_join | 47.592 | 45.633 | 51.540 | 46.233 | 46.928 |
| full_recompute | 498.662 | 489.226 | 489.095 | 486.145 | 470.941 |
| openivm_append | 24.545 | 18.600 | 20.469 | 20.707 | 18.760 |
| openivm_recompute | 17.170 | 14.876 | 16.921 | 15.190 | 15.187 |

#### remove_arbitrary

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 34.481 | 14.751 | 16.087 | 17.890 | 17.312 |
| affected_update_incremental | 50.830 | 17.249 | 18.040 | 20.208 | 20.338 |
| affected_update_insert_update | 26.867 | 19.874 | 21.273 | 23.008 | 22.489 |
| affected_update_prefix_asof | 77.537 | 49.214 | 49.586 | 65.025 | 52.539 |
| affected_update_range_join | 49.018 | 39.257 | 43.668 | 45.690 | 43.756 |
| full_recompute | 484.296 | 466.225 | 489.370 | 488.082 | 488.558 |
| openivm_append | 23.521 | 16.531 | 18.481 | 20.024 | 19.433 |
| openivm_recompute | 30.261 | 13.273 | 15.624 | 16.992 | 16.491 |

#### remove_last

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 18.345 | 15.391 | 15.406 | 9.622 | 17.870 |
| affected_update_incremental | 31.074 | 13.751 | 24.130 | 12.881 | 16.024 |
| affected_update_insert_update | 18.383 | 13.716 | 17.048 | 11.144 | 17.249 |
| affected_update_prefix_asof | 56.590 | 36.696 | 48.960 | 26.868 | 48.281 |
| affected_update_range_join | 40.567 | 30.484 | 34.327 | 23.947 | 35.238 |
| full_recompute | 496.214 | 509.374 | 509.268 | 496.619 | 494.770 |
| openivm_append | 20.998 | 16.887 | 17.720 | 14.783 | 24.048 |
| openivm_recompute | 23.038 | 13.915 | 14.722 | 9.708 | 18.572 |

#### mix

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 21.398 | 13.860 | 14.697 | 13.899 | 18.905 |
| affected_update_incremental | 50.424 | 21.046 | 25.185 | 25.757 | 24.697 |
| affected_update_insert_update | 30.873 | 21.062 | 19.341 | 18.474 | 23.790 |
| affected_update_prefix_asof | 91.888 | 42.035 | 43.312 | 40.275 | 52.511 |
| affected_update_range_join | 80.290 | 42.482 | 52.800 | 48.118 | 56.139 |
| full_recompute | 571.521 | 534.669 | 509.314 | 509.333 | 570.785 |
| openivm_append | 31.482 | 17.879 | 18.769 | 22.883 | 23.345 |
| openivm_recompute | 21.825 | 13.801 | 14.038 | 12.726 | 17.394 |

### no primary / unique key
If there is no primary / unique key, we cannot distinguish insert and update.
- update (1, 20) -> (1, 25)
- delete (1, 25) then insert (1, 20)
Theses two are the same.

#### insert_arbitrary

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 18.736 | 15.505 | 16.936 | 18.020 | 15.164 |
| full_recompute | 521.548 | 488.795 | 461.043 | 481.686 | 495.145 |
| openivm_append | 22.670 | 21.477 | 23.109 | 21.435 | 21.790 |
| openivm_recompute | 18.504 | 15.430 | 16.591 | 14.122 | 15.438 |

#### insert_last

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 15.179 | 16.307 | 13.578 | 15.081 | 11.249 |
| full_recompute | 457.382 | 499.923 | 448.435 | 463.048 | 446.618 |
| openivm_append | 10.385 | 8.855 | 8.078 | 8.768 | 8.088 |
| openivm_recompute | 11.122 | 16.074 | 13.816 | 15.217 | 10.491 |

#### update

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 17.934 | 14.388 | 15.425 | 15.195 | 14.855 |
| full_recompute | 455.371 | 464.372 | 466.802 | 524.066 | 463.338 |
| openivm_append | 22.681 | 17.897 | 18.200 | 17.286 | 17.226 |
| openivm_recompute | 36.195 | 13.626 | 14.577 | 15.201 | 14.351 |

#### remove_arbitrary

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 18.368 | 14.847 | 15.941 | 15.151 | 23.189 |
| full_recompute | 457.686 | 470.137 | 454.463 | 454.232 | 448.926 |
| openivm_append | 18.129 | 17.044 | 17.911 | 17.191 | 18.316 |
| openivm_recompute | 15.667 | 14.111 | 15.577 | 14.597 | 15.655 |

#### remove_last

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 15.715 | 11.392 | 12.543 | 8.073 | 14.830 |
| full_recompute | 445.857 | 455.102 | 431.515 | 447.975 | 431.912 |
| openivm_append | 16.513 | 13.649 | 14.441 | 10.646 | 17.625 |
| openivm_recompute | 15.833 | 11.469 | 12.178 | 8.160 | 15.464 |

#### mix

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 16.015 | 11.125 | 12.172 | 12.197 | 14.980 |
| full_recompute | 421.740 | 425.181 | 427.748 | 426.624 | 425.796 |
| openivm_append | 17.443 | 12.614 | 14.010 | 13.506 | 16.843 |
| openivm_recompute | 14.282 | 10.396 | 11.475 | 11.478 | 14.229 |

