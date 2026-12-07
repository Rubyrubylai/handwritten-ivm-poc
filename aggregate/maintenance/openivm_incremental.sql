-- Handwritten reference to OpenIVM CompileAggregateGroups, not an extension run.
-- sales.amount is NOT NULL, so no additional non-null count is needed.
-- Run after aggregate/delta.sql.
BEGIN TRANSACTION;

WITH refresh_cte AS (
    SELECT id, account, SUM(w * amount) AS total_amount, SUM(w) AS row_count
    FROM signed_delta
    GROUP BY id, account
)
MERGE INTO mv_sum_state v
USING refresh_cte d
ON v.id IS NOT DISTINCT FROM d.id
   AND v.account IS NOT DISTINCT FROM d.account
WHEN MATCHED AND v.row_count + d.row_count = 0 THEN DELETE
WHEN MATCHED THEN UPDATE SET
    total_amount = v.total_amount + d.total_amount,
    row_count = v.row_count + d.row_count
WHEN NOT MATCHED AND d.row_count <> 0 THEN
    INSERT (id, account, total_amount, row_count)
    VALUES (d.id, d.account, d.total_amount, d.row_count);

DROP TABLE signed_delta;
COMMIT;
