-- 找到新增或更新資料在舊 MV 中的累積值
-- -- 0.0616s
-- SELECT d.ts, m.ts AS prev_ts, m.window_sum
-- FROM signed_delta d
-- ASOF LEFT JOIN mv m
--     ON d.account_id = m.account_id
--    AND d.ts > m.ts;

-- 0.0104s
CREATE TEMP TABLE start_row AS
SELECT d.id,
       COALESCE(ARG_MAX(m.window_sum, m.ts), 0) AS old_window_sum
FROM signed_delta d
LEFT JOIN mv m
    ON d.account_id = m.account_id
   AND d.ts >= m.ts -- 更新時是更新在自己身上
WHERE d.w = 1
GROUP BY d.id;

-- 更新後面的資料
-- 先找出更新的點在哪裡
-- 找出哪一段到哪一段要做更新
-- 找出受影響的區段
-- 新增、更新、刪除都會影響
CREATE TEMP TABLE updated_row AS
WITH delta_amounts AS (
    SELECT account_id, ts, SUM(amount * w) AS change
    FROM signed_delta
    GROUP BY account_id, ts
)
SELECT account_id,
       ts AS start_ts,
       LEAD(ts) OVER ( -- 區間的終點
           PARTITION BY account_id ORDER BY ts
       ) AS end_ts,
       SUM(change) OVER (
           PARTITION BY account_id ORDER BY ts
       ) AS adjustment
FROM delta_amounts;

-- 刪除
-- DELETE FROM mv
-- WHERE id IN (
--     SELECT id FROM signed_delta
--     GROUP BY id
--     HAVING SUM(w) < 0
-- );
DELETE FROM mv
WHERE id IN (
    SELECT id FROM signed_delta WHERE w = -1
);

-- 更新區間內的舊資料
UPDATE mv AS m
SET window_sum = m.window_sum + u.adjustment
FROM updated_row u
WHERE m.account_id = u.account_id
  AND m.ts >= u.start_ts
  AND (m.ts < u.end_ts OR u.end_ts IS NULL);

-- -- 新增
-- -- 累積更新值
-- CREATE TEMP TABLE rolling_sum AS
-- SELECT id, account_id, ts, amount
--        SUM(amount) OVER (
--            PARTITION BY account_id
--            ORDER BY ts
--            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
--        ) AS window_sum
-- FROM signed_delta;

-- -- 前一個 + 累積值
-- INSERT INTO mv
-- SELECT id, account_id, ts, amount, r.window_sum + s.window_sum
-- FROM rolling_sum r
-- JOIN start_row s ON r.id = s.id;
INSERT INTO mv
SELECT d.id, d.account_id, d.ts, d.amount,
       s.old_window_sum + u.adjustment
FROM signed_delta d
JOIN start_row s ON d.id = s.id
JOIN updated_row u
    ON d.account_id = u.account_id
   AND d.ts = u.start_ts
WHERE d.w = 1;

DROP TABLE start_row;
DROP TABLE updated_row;
DROP TABLE signed_delta;
