SET threads = 1;
CREATE TABLE sales (id INTEGER PRIMARY KEY, account INTEGER NOT NULL, amount BIGINT);
INSERT INTO sales
SELECT i, i, 10 + i
FROM range(1, 10) t(i);
INSERT INTO sales VALUES (11, 1, NULL);
