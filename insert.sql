INSERT INTO sales VALUES (10001, 1, 50), (10002, 2, 70);
UPDATE sales SET amount = amount + 10 WHERE id IN (1, 2, 3, 10001);
UPDATE sales SET amount = amount - 3 WHERE id IN (1, 2, 10001);
DELETE FROM sales WHERE id IN (3, 4, 10002);
INSERT INTO sales VALUES (3, 2, 99);
UPDATE sales SET account = 2 WHERE id = 1;

-- 10001: 1, 50+10-3
-- 10002: 2, 70(delete)
-- 1: 2(update), 11+10-3
-- 2: +10-3
-- 3: +10(delete)
-- 4: (delete)
-- 3: 2, 99
