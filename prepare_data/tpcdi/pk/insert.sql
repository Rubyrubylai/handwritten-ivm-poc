INSERT INTO transactions
SELECT (SELECT COALESCE(MAX(id), 0) FROM transactions) + row_number() OVER (),
       CT_CA_ID, CT_DTS,
       CASE WHEN CDC_FLAG = 'I' THEN CAST(CT_AMT * 100 AS BIGINT)
            ELSE error('CashTransaction CDC_FLAG must be I') END
FROM read_csv(getvariable('tpcdi_dir') || '/Batch' || getvariable('tpcdi_batch') || '/CashTransaction.txt',
    delim = '|', header = false, auto_detect = false, parallel = false,
    columns = {'CDC_FLAG': 'VARCHAR', 'CDC_DSN': 'BIGINT',
               'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
               'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'});
