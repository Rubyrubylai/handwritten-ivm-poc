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

### Comparison across schemas

#### Comparison: insert_arbitrary

![insert_arbitrary: maintenance time by method and schema](images/schema_comparison_insert_arbitrary.png)

#### Comparison: insert_last

![insert_last: maintenance time by method and schema](images/schema_comparison_insert_last.png)

#### Comparison: update

![update: maintenance time by method and schema](images/schema_comparison_update.png)

#### Comparison: remove_arbitrary

![remove_arbitrary: maintenance time by method and schema](images/schema_comparison_remove_arbitrary.png)

#### Comparison: remove_last

![remove_last: maintenance time by method and schema](images/schema_comparison_remove_last.png)

#### Comparison: mix

![mix: maintenance time by method and schema](images/schema_comparison_mix.png)

### primary key without index on mv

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

### primary key

Same runs as above, with `ALTER TABLE mv ADD PRIMARY KEY (id);` at the end of `setup/pk.sql`.

#### insert_arbitrary

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 26.018 | 20.719 | 19.464 | 19.447 | 19.867 |
| affected_update_incremental | 24.920 | 14.597 | 14.818 | 14.905 | 14.267 |
| affected_update_insert_update | 17.510 | 13.880 | 18.564 | 12.862 | 14.600 |
| affected_update_prefix_asof | 50.221 | 36.505 | 34.403 | 35.681 | 35.364 |
| affected_update_range_join | 46.369 | 40.071 | 48.050 | 47.240 | 38.172 |
| full_recompute | 9042.933 | 8937.221 | 9177.674 | 9503.829 | 9269.245 |
| openivm_append | 40.924 | 28.249 | 30.488 | 27.898 | 27.374 |
| openivm_recompute | 27.224 | 20.622 | 22.481 | 17.542 | 20.729 |

#### insert_last

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 17.196 | 22.172 | 18.804 | 19.495 | 14.536 |
| affected_update_incremental | 19.068 | 18.706 | 17.414 | 15.406 | 15.050 |
| affected_update_insert_update | 21.305 | 14.947 | 11.881 | 12.671 | 10.124 |
| affected_update_prefix_asof | 41.536 | 42.378 | 36.293 | 42.338 | 30.443 |
| affected_update_range_join | 33.326 | 46.052 | 36.187 | 38.245 | 30.816 |
| full_recompute | 9059.029 | 10661.821 | 9367.017 | 9294.248 | 8878.994 |
| openivm_append | 21.646 | 14.789 | 14.109 | 14.230 | 12.015 |
| openivm_recompute | 19.365 | 25.457 | 20.197 | 26.620 | 15.272 |

#### update

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 24.427 | 19.256 | 25.547 | 20.320 | 20.159 |
| affected_update_incremental | 37.419 | 18.519 | 28.985 | 23.825 | 21.091 |
| affected_update_insert_update | 31.426 | 15.737 | 19.550 | 15.957 | 17.657 |
| affected_update_prefix_asof | 63.590 | 54.352 | 54.689 | 49.978 | 48.887 |
| affected_update_range_join | 73.790 | 43.935 | 48.996 | 44.499 | 50.719 |
| full_recompute | 9557.524 | 9487.336 | 9400.032 | 9176.380 | 9091.713 |
| openivm_append | 25.029 | 24.810 | 28.143 | 31.436 | 26.851 |
| openivm_recompute | 24.163 | 21.865 | 25.550 | 22.943 | 22.064 |

#### remove_arbitrary

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 17.556 | 15.427 | 18.206 | 19.648 | 18.795 |
| affected_update_incremental | 12.130 | 10.951 | 11.915 | 12.913 | 12.288 |
| affected_update_insert_update | 25.022 | 13.876 | 14.956 | 15.860 | 15.789 |
| affected_update_prefix_asof | 70.629 | 45.063 | 41.919 | 50.921 | 48.504 |
| affected_update_range_join | 36.896 | 33.199 | 35.919 | 39.995 | 38.142 |
| full_recompute | 8900.030 | 8729.557 | 8766.262 | 8756.505 | 8761.926 |
| openivm_append | 20.662 | 20.589 | 22.476 | 23.640 | 23.911 |
| openivm_recompute | 18.439 | 16.638 | 19.358 | 20.922 | 18.945 |

#### remove_last

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 17.536 | 14.385 | 16.487 | 10.388 | 18.187 |
| affected_update_incremental | 30.215 | 10.756 | 12.253 | 9.564 | 12.009 |
| affected_update_insert_update | 11.730 | 10.577 | 11.447 | 7.962 | 13.425 |
| affected_update_prefix_asof | 49.037 | 32.500 | 36.291 | 22.872 | 43.879 |
| affected_update_range_join | 34.474 | 27.651 | 29.790 | 21.242 | 32.535 |
| full_recompute | 8765.958 | 8695.391 | 8884.802 | 8707.911 | 8720.794 |
| openivm_append | 32.718 | 19.577 | 21.081 | 13.963 | 26.039 |
| openivm_recompute | 18.152 | 16.731 | 18.762 | 10.836 | 23.425 |

#### mix

| Method | batch1 (ms) | batch2 (ms) | batch3 (ms) | batch4 (ms) | batch5 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| affected_update_delete_than_insert | 17.435 | 15.629 | 16.406 | 15.658 | 20.115 |
| affected_update_incremental | 16.641 | 16.358 | 16.597 | 15.914 | 18.676 |
| affected_update_insert_update | 25.329 | 14.772 | 15.379 | 14.753 | 14.058 |
| affected_update_prefix_asof | 41.637 | 37.743 | 40.711 | 39.220 | 42.671 |
| affected_update_range_join | 63.469 | 41.135 | 41.358 | 39.401 | 43.428 |
| full_recompute | 8819.675 | 8747.790 | 8722.664 | 8708.430 | 8696.016 |
| openivm_append | 21.376 | 20.559 | 22.086 | 19.690 | 25.563 |
| openivm_recompute | 17.914 | 16.810 | 18.614 | 15.900 | 21.742 |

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

