INSERT INTO sales
SELECT CT_DTS, CT_CA_ID, CT_AMT * 100 AS BIGINT
FROM read_csv(getvariable('tpcdi_dir') || '/Batch' || getvariable('tpcdi_batch') || '/CashTransaction.txt',
    delim = '|', header = false, auto_detect = false, parallel = false,
    columns = {'CDC_FLAG': 'VARCHAR', 'CDC_DSN': 'BIGINT',
               'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
               'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'});
