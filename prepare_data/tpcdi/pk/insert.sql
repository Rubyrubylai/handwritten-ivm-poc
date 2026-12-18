INSERT INTO sales
SELECT id, account, amount
FROM cash_transactions WHERE batch = getvariable('tpcdi_batch');
