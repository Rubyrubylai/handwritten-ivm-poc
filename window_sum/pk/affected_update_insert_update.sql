-- 同一組的會根據 account_id 跟 ts 聚合在一起
-- 找到真的要更新的資料
-- 同一個 id 又新增又刪除 -> 抵銷

-- 找到新增的列中依照排序最小的 id，這樣就代表他之後的都要更新
CREATE TEMP TABLE first_row AS
SELECT 
-- ARG_MIN(id, ts) AS id, 
account_id, 
min(ts) AS ts, 
-- SUM(amount * w) as amount
FROM signed_delta GROUP BY account_id;

-- -- 找到所有受影響的 account
-- CREATE TEMP TABLE affected_row AS
-- SELECT m.id FROM first_row u
-- LEFT JOIN mv m 
-- ON u.account_id = m.account_id AND u.ts < m.ts;

-- -- 找到被刪除的資料
-- -- delta 已經包含所有被刪除的
-- -- 怎麼知道是刪除還是更新?
-- -- 更新的話會有 -1/+1，但刪除只會有 -1 -> 如果全部只有 -1 就是刪除
-- CREATE TEMP TABLE deleted_ids AS
-- SELECT id
-- FROM signed_delta GROUP BY id
-- HAVING SUM(w) < 0;
-- DELETE FROM mv
-- WHERE id IN (SELECT * FROM deleted_ids);
-- 刪除
DELETE FROM mv
WHERE id IN (
    SELECT id FROM signed_delta
    GROUP BY id
    HAVING SUM(w) < 0
);

-- TODO: 如果插入在列的比較後方，應該就有用？
-- 更新受影響的 account
-- 找到這個 partition 中最一開始的值

-- 要先 insert，聚合的值先當作 0
-- 沒有規定排序誰先誰後，所以可以直接插入
INSERT INTO mv
SELECT id, account_id, ts, amount, 0
FROM signed_delta
WHERE id IN (
  SELECT id FROM signed_delta
    GROUP BY id
    HAVING SUM(w) > 0
);

-- update
-- 直接重算整個
-- UPDATE mv SET window_sum = t.window_sum
-- FROM (
--     SELECT id, account_id, ts, amount,
--        SUM(amount) OVER (
--            PARTITION BY account_id
--            ORDER BY ts
--            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
--        ) AS window_sum
--     FROM transactions t
--     JOIN first_row f ON t.account_id = f.account_id
-- ) t
-- WHERE mv.ts >= f.ts;
UPDATE mv SET
    account_id = r.account_id,
    ts = r.ts,
    amount = r.amount,
    window_sum = r.window_sum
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
) r
WHERE mv.id = r.id
  AND r.ts >= r.first_ts;

-- 用前面累積增加 -> recursive 帶下去（不可能）
-- 應該是會太慢

DROP TABLE first_row;
DROP TABLE signed_delta;

