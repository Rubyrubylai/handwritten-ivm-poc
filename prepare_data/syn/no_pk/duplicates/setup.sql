SET threads = 1;
-- No primary key: ts may repeat inside an account_id, rows may be identical, amount may be NULL.
CREATE TABLE transactions (account_id BIGINT NOT NULL, ts TIMESTAMP NOT NULL, amount BIGINT);

-- Hand-written edge cases
INSERT INTO transactions VALUES
(1, TIMESTAMP '2024-01-01 00:00:01', 10),
(1, TIMESTAMP '2024-01-01 00:00:02', 20), (1, TIMESTAMP '2024-01-01 00:00:02', 40), (1, TIMESTAMP '2024-01-01 00:00:02', 30), (1, TIMESTAMP '2024-01-01 00:00:02', 20), (1, TIMESTAMP '2024-01-01 00:00:02', NULL), -- tied peers, two identical rows
(1, TIMESTAMP '2024-01-01 00:00:06', 30), (1, TIMESTAMP '2024-01-01 00:00:06', NULL),
(2, TIMESTAMP '2024-01-01 00:00:07', 20), (2, TIMESTAMP '2024-01-01 00:00:08', 20), (2, TIMESTAMP '2024-01-01 00:00:08', 20), (2, TIMESTAMP '2024-01-01 00:00:09', NULL),
(3, TIMESTAMP '2024-01-01 00:00:03', 5), (3, TIMESTAMP '2024-01-01 00:00:03', 5), (3, TIMESTAMP '2024-01-01 00:00:04', NULL);

-- Bulk rows with many duplicate timestamps per account_id
INSERT INTO transactions
SELECT i % 5, TIMESTAMP '2024-01-01' + (100 + i // 4) * INTERVAL 1 SECOND,
       CASE WHEN i % 11 = 0 THEN NULL ELSE i % 7 END
FROM range(0, 2000) t(i);
