-- No surrogate key. Keep every transaction, even if all projected fields match.
SET threads = 4;
SET preserve_insertion_order = true;
CREATE TABLE transactions (account_id BIGINT NOT NULL, ts TIMESTAMP NOT NULL, amount BIGINT);
INSERT INTO transactions
SELECT CT_CA_ID, CT_DTS, CAST(CT_AMT * 100 AS BIGINT)
FROM read_csv(getvariable('tpcdi_dir') || '/Batch1/CashTransaction.txt',
    delim = '|', header = false, auto_detect = false, parallel = false,
    columns = {'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
               'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'});
