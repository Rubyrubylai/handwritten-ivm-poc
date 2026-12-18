-- Keep physical input order for the driver's seeded row selection.
ALTER TABLE transactions RENAME TO raw_transactions;
CREATE TABLE transactions (id BIGINT PRIMARY KEY, account_id BIGINT NOT NULL, ts TIMESTAMP NOT NULL, amount BIGINT);
INSERT INTO transactions
SELECT rowid + 1, account_id, ts, amount
FROM raw_transactions ORDER BY rowid;
DROP TABLE raw_transactions;
