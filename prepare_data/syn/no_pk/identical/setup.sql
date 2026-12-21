SET threads = 1;
-- No primary key. Every timestamp starts out distinct, so the only ties
-- and identical rows come from the changes in insert.sql.
CREATE TABLE transactions (account_id BIGINT NOT NULL, ts TIMESTAMP NOT NULL, amount BIGINT);
INSERT INTO transactions VALUES
(1, TIMESTAMP '2024-01-01 00:00:01', 10),
(1, TIMESTAMP '2024-01-01 00:00:02', 20),
(1, TIMESTAMP '2024-01-01 00:00:06', 30),
(2, TIMESTAMP '2024-01-01 00:00:07', 20),
(2, TIMESTAMP '2024-01-01 00:00:08', 20);
