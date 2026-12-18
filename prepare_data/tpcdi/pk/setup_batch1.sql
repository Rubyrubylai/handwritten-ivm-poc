SET threads = 4;
SET preserve_insertion_order = true;

CREATE TABLE sales (
    id BIGINT PRIMARY KEY,
    account BIGINT NOT NULL,
    ts TIMESTAMP NOT NULL,
    amount BIGINT
);
INSERT INTO sales
SELECT ROW_NUMBER() OVER () AS id, CT_CA_ID AS account, CT_DTS AS ts,
       CAST(CT_AMT * 100 AS BIGINT) AS amount
FROM read_csv(getvariable('tpcdi_dir') || '/Batch1/CashTransaction.txt',
    delim = '|', header = false, auto_detect = false, parallel = false,
    columns = {'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
               'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'});

-- requested changes cannot larger than current rows
SELECT CASE WHEN COUNT(*) >= getvariable('amount_updates') THEN true
            ELSE error('--changes exceeds the number of TPC-DI Batch1 rows') END AS input_check
FROM sales;
