.mode box

.print '== 1. Setup data: sales'
.read prepare_data/syn/setup.sql
SELECT * FROM sales ORDER BY account, id;

.print '== 2. Setup MV: mv'
.read window_max/setup.sql
SELECT * FROM mv ORDER BY account, id;

.print '== 3. Snapshot: sales_before'
.read snapshot.sql
SELECT COUNT(*) AS snapshot_rows FROM sales_before;

.print '== 4. Insert data: sales after changes'
.read prepare_data/syn/insert.sql
SELECT * FROM sales ORDER BY account, id;

.print '== 5. Delta: signed_delta'
.read window_max/delta.sql
SELECT * FROM signed_delta ORDER BY account, id, w;

-- .print '== 6. Maintenance: mv after refresh'
-- .read window_max/maintenance/openivm_recompute.sql
-- SELECT * FROM mv ORDER BY account, id;

-- .print '== 7. Verify'
-- .read window_max/verify.sql

-- 8. Drop the snapshot, ready for the next batch
-- DROP TABLE sales_before;
