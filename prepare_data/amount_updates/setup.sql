SET threads = 1;

CREATE TABLE sales (id BIGINT PRIMARY KEY, ts BIGINT NOT NULL, amount BIGINT);
INSERT INTO sales
SELECT i, i * 10, CASE WHEN i % 17 = 0 THEN NULL ELSE (i % 101) - 50 END
FROM range(1, getvariable('benchmark_rows') + 1) t(i);
