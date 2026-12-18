-- No surrogate key. Keep every transaction, even if all projected fields match.
SET threads = 4;
SET preserve_insertion_order = true;
CREATE TABLE sales (ts TIMESTAMP NOT NULL, account BIGINT NOT NULL, amount BIGINT NOT NULL);
INSERT INTO sales
SELECT CT_DTS, CT_CA_ID, CAST(CT_AMT * 100 AS BIGINT)
FROM read_csv(getvariable('tpcdi_dir') || '/Batch1/CashTransaction.txt',
    delim = '|', header = false, auto_detect = false, parallel = false,
    columns = {'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
               'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'});
