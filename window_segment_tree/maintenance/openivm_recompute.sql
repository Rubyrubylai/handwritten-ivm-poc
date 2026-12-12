BEGIN TRANSACTION;

CREATE TEMP TABLE refresh_needed AS SELECT EXISTS (SELECT 1 FROM signed_delta) AS needed;

DELETE FROM mv WHERE (SELECT needed FROM refresh_needed);

INSERT INTO mv
SELECT id, ts, amount,
       SUM(amount) OVER (
           ORDER BY ts
           ROWS BETWEEN (getvariable('frame_preceding')) PRECEDING AND CURRENT ROW
       ) AS window_total
FROM sales
WHERE (SELECT needed FROM refresh_needed);

DROP TABLE refresh_needed;
DROP TABLE signed_delta;
COMMIT;
