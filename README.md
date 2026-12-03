# Handwritten IVM PoC

This project compares the performance of different handwritten maintenance SQL queries that update an MV after the same changes to the source data.

`sales` is the source table. `mv` is a table that stores the materialized query result and must be updated manually.
The current query computes a cumulative SUM for each `account`, ordered by `id`.

## Manual workflow

```text
setup.sql → snapshot.sql → insert.sql → delta.sql
    → choose one SQL file from maintenance/ → apply.sql → verify.sql
```

Open a terminal in the project directory and run:

```bash
duckdb -no-init :memory:
```

Run all the following steps in the same DuckDB connection.

### 1. Set up the data, save its old state, and change the source table

```text
.read setup.sql
.read snapshot.sql
.read insert.sql
.read delta.sql
```

At this point, `sales` contains the changes, `mv` still contains the old result, and the delta has been prepared. You can inspect them:

```sql
SELECT * FROM sales ORDER BY id LIMIT 10;
SELECT * FROM mv ORDER BY id LIMIT 10;
SELECT * FROM signed_delta ORDER BY account, id, w;
SELECT * FROM delta_amounts ORDER BY account, id;
```

### 2. Choose one maintenance SQL file

Use delta prefix sums and ASOF JOIN:

```text
.read maintenance/prefix_asof.sql
```

Or use range JOIN:

```text
.read maintenance/range_join.sql
```

Run only one method per experiment. Both methods create `adjustments` and `new_rows`. They have not updated `mv` yet.

```sql
SELECT * FROM adjustments ORDER BY id LIMIT 20;
SELECT * FROM new_rows ORDER BY id;
```

### 3. Update the MV and verify the result

```text
.read apply.sql
.read verify.sql
```

`PASS` means the MV matches the result of the original query. You can then inspect the updated MV:

```sql
SELECT * FROM mv ORDER BY id LIMIT 20;
```

To test the other method, run `.open :memory:` to open a fresh database, then repeat the workflow from `setup.sql`.
This gives both methods the same initial data and source changes.

## What each SQL file does

| File | Purpose |
|---|---|
| `setup.sql` | Creates source data and the initial MV. |
| `snapshot.sql` | Saves the source data before changes. |
| `insert.sql` | Applies changes to the source table. |
| `delta.sql` | Computes the signed delta from the snapshots. |
| `maintenance/range_join.sql` | Calculates adjustments using range JOIN. |
| `maintenance/prefix_asof.sql` | Calculates adjustments using delta prefix sums and ASOF JOIN. |
| `apply.sql` | Writes the changes to the MV. |
| `verify.sql` | Verifies MV results. |

## OpenIVM reference path

[OpenIVM running-sum pseudo-SQL](reference/openivm_running_sum.sql) shows how
native OpenIVM refreshes the same running total. By default it recomputes
affected accounts. The opt-in append path seeds each eligible account from its
last stored running total and computes a window over just the new rows.

To try the reference, run `.read reference/openivm_running_sum.sql` immediately
after `.read delta.sql`, then run `.read verify.sql`. For an insert-only batch,
enable the append path in this reference with
`SET VARIABLE openivm_running_window_incremental = true;` before reading the
reference file. A batch with deletions or updates uses recomputation.

## Compare maintenance performance with Python

Open a terminal in the project directory and run:

```bash
python3 run.py --repeats 10
```

`run.py` automatically runs the workflow for each SQL file in `maintenance/`, using the same initial data and DML batch.
Each sample uses a fresh database in memory. The script discards one warmup per method, varies the execution order between rounds, runs the requested number of measured samples, and verifies every result.

Compare the median `refresh` values in the final `Median maintenance time` section. Times are in milliseconds. The measured interval is:

```text
delta.sql → selected maintenance SQL → apply.sql (including commit)
```

Edit the data size in `setup.sql` or the change batch in `insert.sql` to explore how delta size and change positions affect performance.
Use the same data, change batch, and threads setting for both methods. 
