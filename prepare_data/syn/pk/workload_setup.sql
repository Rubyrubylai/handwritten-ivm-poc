-- Same rows as ../no_pk/workload_setup.sql, plus id = rowid + 1 in insertion order.
-- Start with distinct timestamps and non-NULL amounts so the running SUM
-- methods can exercise their incremental paths before any changes.
SET threads = 1;
CREATE TABLE transactions (id BIGINT PRIMARY KEY, account_id BIGINT NOT NULL, ts TIMESTAMP NOT NULL, amount BIGINT);
INSERT INTO transactions
SELECT i, i % 10, TIMESTAMP '2024-01-01' + i * INTERVAL 10 SECOND, (i % 101) - 50
FROM range(1, getvariable('benchmark_rows') + 1) t(i);
