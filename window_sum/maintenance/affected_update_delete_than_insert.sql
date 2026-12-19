BEGIN TRANSACTION;

-- 找到每個 partition 最早發生變動的位置
CREATE TEMP TABLE first_row AS
SELECT account_id, MIN(ts) AS ts
FROM signed_delta
GROUP BY account_id;

-- 刪除受影響的列
DELETE FROM mv
USING first_row f
WHERE mv.account_id = f.account_id
  AND mv.ts >= f.ts;

-- 只對受影響的 partition 重新計算 window sum
-- 只插入受影響的列
INSERT INTO mv
SELECT id, account_id, ts, amount, window_sum
FROM (
    SELECT t.id, t.account_id, t.ts, t.amount,
           f.ts AS first_ts,
           SUM(t.amount) OVER (
               PARTITION BY t.account_id
               ORDER BY t.ts
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS window_sum
    FROM transactions t
    JOIN first_row f ON t.account_id = f.account_id
) t
WHERE ts >= first_ts;

DROP TABLE first_row;
DROP TABLE signed_delta;

COMMIT;
