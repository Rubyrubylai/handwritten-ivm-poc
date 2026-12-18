SET threads = 1;
CREATE TABLE transactions (id BIGINT PRIMARY KEY, account_id BIGINT NOT NULL, ts TIMESTAMP NOT NULL, amount BIGINT);
INSERT INTO transactions
SELECT i, i % 10, TIMESTAMP '2024-01-01' + i * INTERVAL 10 SECOND,
       CASE WHEN i % 17 = 0 THEN NULL ELSE (i % 101) - 50 END
FROM range(1, getvariable('benchmark_rows') + 1) t(i);
