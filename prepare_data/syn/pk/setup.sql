-- Same example as syn, with gaps for new rows and distinct keys for peers.
SET threads = 1;
CREATE TABLE sales (id BIGINT PRIMARY KEY, account INTEGER NOT NULL, amount BIGINT NOT NULL);
INSERT INTO sales VALUES
(1000000, 1, 10),
(2000000, 1, 60),
(2000001, 1, 40),
(2000002, 1, 50),
(6000000, 1, 30),
(7000000, 2, 20),
(8000000, 2, 20);
