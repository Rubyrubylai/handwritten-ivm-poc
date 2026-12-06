SET threads = 1;
SET preserve_insertion_order = true;

-- Historical files have four columns; incremental files add CDC_FLAG and CDC_DSN.
-- Keep file order as the tiebreaker for transactions with identical timestamps.
CREATE TEMP TABLE cash_transactions AS
WITH source AS (
    SELECT 1 AS batch, row_number() OVER () AS source_row,
           CT_CA_ID AS account, CT_DTS AS transaction_time, CT_AMT AS amount
    FROM read_csv(getvariable('tpcdi_dir') || '/Batch1/CashTransaction.txt',
        delim = '|', header = false, auto_detect = false, parallel = false,
        columns = {'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
                   'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'})
    UNION ALL
    SELECT 2, row_number() OVER (), CT_CA_ID, CT_DTS,
           CASE WHEN CDC_FLAG = 'I' THEN CT_AMT
                ELSE error('CashTransaction CDC_FLAG must be I') END
    FROM read_csv(getvariable('tpcdi_dir') || '/Batch2/CashTransaction.txt',
        delim = '|', header = false, auto_detect = false, parallel = false,
        columns = {'CDC_FLAG': 'VARCHAR', 'CDC_DSN': 'BIGINT',
                   'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
                   'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'})
    UNION ALL
    SELECT 3, row_number() OVER (), CT_CA_ID, CT_DTS,
           CASE WHEN CDC_FLAG = 'I' THEN CT_AMT
                ELSE error('CashTransaction CDC_FLAG must be I') END
    FROM read_csv(getvariable('tpcdi_dir') || '/Batch3/CashTransaction.txt',
        delim = '|', header = false, auto_detect = false, parallel = false,
        columns = {'CDC_FLAG': 'VARCHAR', 'CDC_DSN': 'BIGINT',
                   'CT_CA_ID': 'BIGINT', 'CT_DTS': 'TIMESTAMP',
                   'CT_AMT': 'DECIMAL(18,2)', 'CT_NAME': 'VARCHAR'})
)
SELECT row_number() OVER (ORDER BY transaction_time, batch, source_row) AS id,
       batch, source_row, account, transaction_time,
       CAST(amount * 100 AS BIGINT) AS amount
FROM source;

-- Assign IDs once across all batches. Later batches never renumber earlier rows.
CREATE TABLE sales (id BIGINT PRIMARY KEY, account BIGINT NOT NULL, amount BIGINT NOT NULL);
INSERT INTO sales
SELECT id, account, amount FROM cash_transactions WHERE batch = 1;

CREATE VIEW mv_query AS
SELECT id, account, amount,
       SUM(amount) OVER (
           PARTITION BY account ORDER BY id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM sales;

CREATE TABLE mv AS SELECT * FROM mv_query;
