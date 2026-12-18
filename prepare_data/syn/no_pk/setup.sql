SET threads = 1;
CREATE TABLE sales (ts INTEGER, account INTEGER NOT NULL, amount BIGINT NOT NULL);
INSERT INTO sales VALUES
(1, 1, 10),
(2, 1, 60),
(2, 1, 40),
(2, 1, 50),
(6, 1, 30),
(7, 2, 20),
(8, 2, 20);
