SET threads = 1;
CREATE TABLE sales (id INTEGER PRIMARY KEY, account INTEGER NOT NULL, amount BIGINT NOT NULL);
INSERT INTO sales
SELECT i, i % 10, 10 + i % 100
FROM range(1, 10001) t(i);
