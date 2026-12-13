# Handwritten IVM PoC

## IVM flow

```
setup data -> setup MV -> snapshot -> insert data -> delta -> maintenance -> verify -> drop snapshot
```

## Need to consider
Window function can have different combination:
- based on start and end point:
  1. fixed start and fixed end: 
      - unbounded preceding - unbounded following
  2. fixed start and sliding end: 
      - unbounded preceding - preceding 
      - unbounded preceding - current
      - unbounded preceding - following 
  3. sliding start and fixed end:
      - preceding - unbounded following
      - current - unbounded following 
      - following - unbounded following
  2. sliding start and sliding end: 
      - preceding - preceding
      - preceding - current 
      - preceding - following
      - current - current
      - current - following
      - following - following 
- mode:
  1. ROWS
  2. RANGE
  3. GROUPS
  4. EXCLUDE
- order:
  1. with order
  2. w/o order: every value in the same partition is the same
- partition:
  1. with partition
  2. w/o partition: can be treated as a single partition

## Run the benchmark

This benchmark compares the time taken by handwritten incremental maintenance
SQL and full recomputation to update an MV after the same source-data changes.

Install the DuckDB CLI and make sure `duckdb` is available in PATH. Run the
following commands from the project directory.

### Run with synthetic data

```bash
python3 run.py --query window --repeats 10
```

`--query` accepts a folder path (relative to this project or absolute) and defaults
to `window`. The folder must contain `setup.sql`, `delta.sql`, `verify.sql`, and
`maintenance/*.sql`. For example:

```bash
python3 run.py --query window_rolling_count --repeats 10
```

### Run with TPC-DI data

Place the DIGen-generated files under `data/sfN/` then run:

```bash
python3 run.py --query window --tpcdi --sf 3 --repeats 10
```

For another scale factor, change `--sf` and place its files under the matching
`data/sfN/` directory.

The runner discards one warmup, verifies each refresh, and reports the median
maintenance time in milliseconds. TPC-DI runs initialize with Batch1 and apply
Batch2 followed by Batch3, reporting each batch separately.

## Segment-tree amount-update

### Run with synthetic data

```bash
python3 run.py --query window_segment_tree --data amount_updates --repeats 5
python3 run.py --query window_segment_tree --data amount_updates --rows 100000 --changes 10 --batches 3 --preceding 2 --repeats 5
```

### Run with TPC-DI data

```bash
python3 run.py --tpcdi --sf 50 --query window_segment_tree --data amount_updates --repeats 5
python3 run.py --tpcdi --sf 50 --query window_segment_tree --data amount_updates --changes 100 --batches 3 --repeats 5
```
