DELETE FROM mv WHERE id IN (SELECT id FROM changed_ids);
UPDATE mv SET running_total = mv.running_total + a.adjustment
FROM adjustments a WHERE mv.id = a.id;
INSERT INTO mv SELECT * FROM new_rows;

DROP TABLE adjustments;
DROP TABLE new_rows;
DROP TABLE delta_amounts;
DROP TABLE changed_ids;
DROP TABLE signed_delta;
COMMIT;
