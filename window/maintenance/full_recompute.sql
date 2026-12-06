-- Baseline: rebuild the entire MV from the current source, without a delta.
-- Run directly after the source changes; do not run delta.sql first.
BEGIN TRANSACTION;

DELETE FROM mv;
INSERT INTO mv SELECT * FROM mv_query;

COMMIT;
