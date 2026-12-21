-- Run from the project root in a fresh DuckDB session with .read demo-tpcdi.sql
-- python3 run.py --query window_sum --data tpcdi --sf 3 --key pk --workload insert_arbitrary --changes 5 --batches 5 --repeats 3
-- Stop before the first refresh so individual maintenance statements can be profiled.
-- For --key no-pk, replace each pk-only .read with the `-- [no-pk]` line below it
-- and drop the `pk only` lines.
.mode box

.print '== 1. Load TPC-DI SF3 Batch1 with a primary key'
SET VARIABLE tpcdi_dir = 'data/sf3';
-- .read prepare_data/tpcdi/pk/setup.sql
.read prepare_data/tpcdi/no_pk/setup.sql
-- SET VARIABLE next_id = (SELECT COALESCE(MAX(id), 0) + 1 FROM transactions);  -- pk only

.print '== 2. Create the running sum MV'
-- .read window_sum/setup/pk.sql
.read window_sum/setup/no_pk.sql

.print '== 3. Snapshot transactions'
.read snapshot.sql

.print '== 4. Insert 5 arbitrary rows and one later transaction for account 251'
SET VARIABLE benchmark_batch = 1;
SET VARIABLE operation_count = 5;
-- .read prepare_data/workloads/pk/insert_arbitrary.sql
.read prepare_data/workloads/no_pk/insert_arbitrary.sql

-- INSERT INTO transactions VALUES
-- (getvariable('next_id'), 251, TIMESTAMP '2017-06-01 12:00:00', 995);
-- SET VARIABLE next_id = getvariable('next_id') + 1;

.print '== 5. Inspect the delta before maintenance'
.read window_sum/delta.sql
SELECT (SELECT COUNT(*) FROM transactions_before) AS before_rows,
       (SELECT COUNT(*) FROM transactions) AS after_rows,
       (SELECT COUNT(*) FROM signed_delta) AS delta_rows;
SELECT * FROM signed_delta ORDER BY account_id, ts, w;

-- Full window query plan
-- EXPLAIN SELECT * FROM mv_query;
