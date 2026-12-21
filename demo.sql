.mode box
-- Default: PK schema. For no-pk, replace each active .read with the `-- [no-pk]` line below it
-- and drop the `pk only` lines. In commented-out blocks, pick the `[pk]` or `[no-pk]` line.

.print '== 1. Setup data: transactions'
-- .read prepare_data/syn/pk/setup.sql
.read prepare_data/syn/no_pk/setup.sql
SELECT * FROM transactions ORDER BY account_id, ts;

.print '== 2. Setup MV: mv'
-- .read window_sum/setup/pk.sql
.read window_sum/setup/no_pk.sql
SELECT * FROM mv ORDER BY account_id, ts;

.print '== 3. Snapshot: transactions_before'
.read snapshot.sql
SELECT COUNT(*) AS snapshot_rows FROM transactions_before;

.print '== 4. Insert data: transactions after changes'
SET VARIABLE benchmark_batch = 1;  -- pk insert.sql derives ids from it
-- .read prepare_data/syn/pk/insert.sql
.read prepare_data/syn/no_pk/identical/insert.sql
SELECT * FROM transactions ORDER BY account_id, ts;

.print '== 5. Delta: signed_delta'
.read window_sum/delta.sql
SELECT * FROM signed_delta ORDER BY account_id, ts, w;

-- .print '== 6. Maintenance: mv after refresh'
-- [pk] .read window_sum/maintenance/pk/openivm_recompute.sql
-- [no-pk] .read window_sum/maintenance/no_pk/openivm_recompute.sql
-- SELECT * FROM mv ORDER BY account_id, ts;

-- .print '== 7. Verify'
-- .read window_sum/verify.sql

-- 8. Drop the snapshot, ready for the next batch
-- DROP TABLE transactions_before;

-- Artificial workload (same operations as run.py --workload insert_arbitrary).
-- Run in a fresh session instead of steps 1 and 4 above.
-- SET VARIABLE benchmark_rows = 20;
-- [pk] .read prepare_data/workloads/pk/setup.sql
-- [no-pk] .read prepare_data/workloads/no_pk/setup.sql
-- SET VARIABLE next_id = (SELECT COALESCE(MAX(id), 0) + 1 FROM transactions);  -- pk only
-- SET VARIABLE benchmark_batch = 1;
-- SET VARIABLE operation_count = 3;
-- [pk] .read prepare_data/workloads/pk/insert_arbitrary.sql
-- [no-pk] .read prepare_data/workloads/no_pk/insert_arbitrary.sql
