SET threads = 1;
-- No primary key: ts may repeat inside an account, rows may be identical, amount may be NULL.
CREATE TABLE sales (ts INTEGER, account INTEGER NOT NULL, amount BIGINT);

-- Hand-written edge cases
INSERT INTO sales VALUES
(1, 1, 10),
(2, 1, 20), (2, 1, 40), (2, 1, 30), (2, 1, 20), (2, 1, NULL), -- tied peers, two identical rows
(6, 1, 30), (6, 1, NULL),
(7, 2, 20), (8, 2, 20), (8, 2, 20), (9, 2, NULL),
(3, 3, 5), (3, 3, 5), (4, 3, NULL);

-- Bulk rows with many duplicate timestamps per account
INSERT INTO sales
SELECT 100 + i // 4, i % 5,
       CASE WHEN i % 11 = 0 THEN NULL ELSE i % 7 END
FROM range(0, 2000) t(i);
