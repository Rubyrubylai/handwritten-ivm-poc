.mode box

.print '== 1. Setup data: transactions'
.read prepare_data/syn/no_pk/setup.sql
SELECT * FROM transactions ORDER BY account_id, ts;

.print '== 2. Setup MV: mv'
.read window_sum/no_pk/setup.sql
SELECT * FROM mv ORDER BY account_id, ts;

.print '== 3. Snapshot: transactions_before'
.read snapshot.sql
SELECT COUNT(*) AS snapshot_rows FROM transactions_before;

.print '== 4. Insert data: transactions after changes'
.read prepare_data/syn/no_pk/insert.sql
SELECT * FROM transactions ORDER BY account_id, ts;

.print '== 5. Delta: signed_delta'
.read window_sum/delta.sql
SELECT * FROM signed_delta ORDER BY account_id, ts, w;

-- .print '== 6. Maintenance: mv after refresh'
-- .read window_sum/no_pk/openivm_recompute.sql
-- SELECT * FROM mv ORDER BY account_id, ts;

-- .print '== 7. Verify'
-- .read window_sum/verify.sql

-- 8. Drop the snapshot, ready for the next batch
-- DROP TABLE transactions_before;
