# Handwritten IVM PoC

## Run the benchmark

This benchmark compares the time taken by handwritten incremental maintenance
SQL and full recomputation to update an MV after the same source-data changes.
Incremental maintenance timing includes delta preparation and applying the
changes to the MV. Full recomputation rebuilds the entire MV without preparing
a delta. Initial setup, source-data changes, snapshots, and correctness checks
are excluded from the measured time.

Install the DuckDB CLI and make sure `duckdb` is available in PATH. Run the
following commands from the project directory.

### Run with synthetic data

```bash
python3 run.py --query window --repeats 10
```

`--query` accepts `window` or `aggregate` and defaults to `window`.

### Run with TPC-DI data

Place the DIGen-generated `CashTransaction.txt` files under
`data/sf3/Batch1/`, `data/sf3/Batch2/`, and `data/sf3/Batch3/`, then run:

```bash
python3 run.py --query window --tpcdi --sf 3 --repeats 10
```

For another scale factor, change `--sf` and place its files under the matching
`data/sfN/` directory.

The runner discards one warmup, verifies each refresh, and reports the median
maintenance time in milliseconds. TPC-DI runs initialize with Batch1 and apply
Batch2 followed by Batch3, reporting each batch separately.
