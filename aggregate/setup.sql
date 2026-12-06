-- A separate grouped SUM MV, in addition to the running-window MV.
-- id is currently a primary key, so each (id, account) group has one row.
CREATE VIEW mv_sum_query AS
SELECT id, account, SUM(amount) AS total_amount
FROM sales
GROUP BY id, account;

-- Keep a row count to distinguish an empty group from a valid zero SUM.
-- Both benchmark methods maintain the same physical state.
CREATE TABLE mv_sum_state AS
SELECT id, account, SUM(amount) AS total_amount, COUNT(*) AS row_count
FROM sales
GROUP BY id, account;

CREATE VIEW mv_sum AS
SELECT id, account, total_amount FROM mv_sum_state;
