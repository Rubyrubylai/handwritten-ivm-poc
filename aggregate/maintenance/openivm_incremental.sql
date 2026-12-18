-- Track non-null amounts separately so an all-NULL group returns NULL.
BEGIN TRANSACTION;

WITH refresh_cte AS (
    SELECT id, account_id, SUM(w * amount) AS total_amount, SUM(w) AS row_count,
           SUM(w * (amount IS NOT NULL)::INT) AS non_null_count
    FROM signed_delta
    GROUP BY id, account_id
)
MERGE INTO mv_sum_state v
USING refresh_cte d
ON v.id IS NOT DISTINCT FROM d.id
   AND v.account_id IS NOT DISTINCT FROM d.account_id
WHEN MATCHED AND v.row_count + d.row_count = 0 THEN DELETE
WHEN MATCHED THEN UPDATE SET
    total_amount = CASE WHEN v.non_null_count + d.non_null_count > 0
                        THEN COALESCE(v.total_amount, 0) + COALESCE(d.total_amount, 0) END,
    non_null_count = v.non_null_count + d.non_null_count,
    row_count = v.row_count + d.row_count
WHEN NOT MATCHED AND d.row_count <> 0 THEN
    INSERT (id, account_id, total_amount, row_count, non_null_count)
    VALUES (d.id, d.account_id, d.total_amount, d.row_count, d.non_null_count);

DROP TABLE signed_delta;
COMMIT;
