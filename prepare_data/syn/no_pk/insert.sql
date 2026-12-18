INSERT INTO sales VALUES (1, 1, 25);
INSERT INTO sales VALUES (2, 1, 30);
-- INSERT INTO sales VALUES (1, 1, 30);
-- INSERT INTO sales VALUES (4, 1, 40);
-- INSERT INTO sales VALUES (7, 2, 20);
-- UPDATE sales SET amount = amount + 10 WHERE ts IN (1, 2, 3, 10001);
-- UPDATE sales SET amount = amount - 3 WHERE ts IN (1, 2, 10001);
-- DELETE FROM sales WHERE ts IN (2);
-- INSERT INTO sales VALUES (3, 2, 99);
-- UPDATE sales SET account = 2 WHERE ts = 1;

-- 10001: 1, 50+10-3
-- 10002: 2, 70(delete)
-- 1: 2(upsedate), 11+10-3
-- 2: +10-3
-- 3: +10(delete)
-- 4: (delete)
-- 3: 2, 99
