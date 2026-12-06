"""Exercise grouped SUM maintenance against full bag equality after each batch."""
from pathlib import Path
import shutil
import subprocess
import unittest

HERE = Path(__file__).resolve().parents[1]


class AggregateMaintenanceTest(unittest.TestCase):
    def test_group_transitions(self):
        cli = shutil.which("duckdb")
        self.assertIsNotNone(cli, "DuckDB CLI must be available in PATH")
        # Allow repeated group keys to exercise real aggregation as well as the
        # project's current primary-key workload. Amount remains NOT NULL.
        initial = """
            CREATE TABLE sales (id INTEGER, account INTEGER NOT NULL, amount BIGINT NOT NULL);
            INSERT INTO sales VALUES
                (1, 10, 5), (1, 10, -5), (2, 20, 7), (3, 30, 9),
                (4, 40, 2), (4, 40, 2), (NULL, 50, 6);
        """
        batches = [
            """
                DELETE FROM sales WHERE id = 2;
                UPDATE sales SET account = 31 WHERE id = 3;
                UPDATE sales SET amount = amount + 1 WHERE id = 4;
                DELETE FROM sales WHERE rowid = (SELECT MIN(rowid) FROM sales WHERE id = 4);
                INSERT INTO sales VALUES (5, 50, 10);
                UPDATE sales SET amount = 11 WHERE id = 5;
                DELETE FROM sales WHERE id = 5;
                INSERT INTO sales VALUES (6, 60, 0);
                UPDATE sales SET amount = 8 WHERE id IS NULL;
            """,
            """
                DELETE FROM sales WHERE id = 1;
                INSERT INTO sales VALUES (2, 20, 0), (3, 31, -9);
                DELETE FROM sales WHERE id = 4;
                INSERT INTO sales VALUES (4, 40, 3);
            """,
            "SELECT 1;",  # An empty net delta must preserve every group.
            "DELETE FROM sales;",
        ]
        verify = (HERE / "aggregate/verify.sql").read_text()
        for method in sorted((HERE / "aggregate/maintenance").glob("*.sql")):
            with self.subTest(method=method.stem):
                sql = initial + (HERE / "aggregate/setup.sql").read_text() + verify
                for changes in batches:
                    sql += (HERE / "snapshot.sql").read_text() + changes
                    if method.stem != "full_recompute":
                        sql += (HERE / "aggregate/delta.sql").read_text()
                    sql += method.read_text() + verify + "DROP TABLE sales_before;"
                result = subprocess.run(
                    [cli, "-no-init", "-bail", "-list", "-noheader", ":memory:"],
                    input=sql, text=True, capture_output=True,
                )
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(result.stdout.splitlines().count("PASS"), len(batches) + 1)


if __name__ == "__main__":
    unittest.main()
