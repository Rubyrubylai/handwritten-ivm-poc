"""Check data selection through the CLI without requiring generated TPC-DI files."""
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]


def bench(*args):
    return subprocess.run([sys.executable, "-B", "run.py", "--repeats", "1", *args],
                          cwd=ROOT, capture_output=True, text=True)


class InputSelection(unittest.TestCase):
    def test_synthetic_schemas(self):
        for key, workload in [("pk", "default"), ("no-pk", "default"),
                              ("pk", "nulls"), ("no-pk", "duplicates"),
                              ("pk", "amount_updates"), ("no-pk", "amount_updates")]:
            with self.subTest(key=key, workload=workload):
                result = bench("--data", "syn", "--key", key, "--workload", workload,
                               "--rows", "100", "--batches", "2")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f"key: {key} | workload: {workload}", result.stdout)
                self.assertIn("PASS", result.stdout)

    def test_legacy_alias(self):
        result = bench("--data", "syn_dup")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Data: syn | key: no-pk | workload: duplicates", result.stdout)

    def test_incompatible_inputs(self):
        for flags in [("--key", "pk"), ("--data", "tpcdi")]:
            result = bench("--workload", "duplicates", *flags)
            self.assertEqual(result.returncode, 2)
            self.assertIn("requires --data syn --key no-pk", result.stderr)


def duckdb(sql):
    result = subprocess.run(["duckdb", "-no-init", "-bail", "-list", "-noheader", ":memory:"],
                            input=sql, text=True, cwd=ROOT, capture_output=True)
    if result.returncode:
        raise AssertionError(result.stderr)
    return result.stdout.strip()


class TransactionSchema(unittest.TestCase):
    def compare_inputs(self, source, batches):
        sql = ["SET VARIABLE tpcdi_dir = 'data/sf3';"]
        for key in ("pk", "no_pk"):
            data = ROOT / "prepare_data" / source / key
            query = ROOT / "window_sum"
            if key == "no_pk":
                query /= key
            sql.extend([f"CREATE SCHEMA {key}; USE {key};",
                        (data / "setup.sql").read_text(),
                        (query / "setup.sql").read_text()])
            for batch in batches:
                sql.extend([f"SET VARIABLE benchmark_batch = {batch};",
                            f"SET VARIABLE tpcdi_batch = {batch};",
                            (data / "insert.sql").read_text()])
        # Peers can be ordered differently, so compare inputs, then verify each output.
        sql.append("""
            SELECT count(*) FROM (
                (SELECT * EXCLUDE (id) FROM pk.transactions EXCEPT ALL SELECT * FROM no_pk.transactions)
                UNION ALL
                (SELECT * FROM no_pk.transactions EXCEPT ALL SELECT * EXCLUDE (id) FROM pk.transactions)
            );
        """)
        for key in ("pk", "no_pk"):
            sql.extend([f"USE {key}; DELETE FROM mv; INSERT INTO mv SELECT * FROM mv_query;",
                        (ROOT / "window_sum/verify.sql").read_text()])
        return duckdb("\n".join(sql)).splitlines()

    def test_equal_timestamp_totals(self):
        self.assertEqual(self.compare_inputs("syn", [1]), ["0", "PASS", "PASS"])

    def test_peer_orders_and_invalid_totals(self):
        query = ROOT / "window_sum"
        for key in ("pk", "no_pk"):
            setup = query / "setup.sql" if key == "pk" else query / "no_pk/setup.sql"
            for amounts, totals, error in [
                ([20, 30], [20, 50], None),
                ([20, 30], [50, 30], None),
                ([20, 30], [50, 50], "No valid peer order"),
                ([20, 30], [19, 50], "No valid peer order"),
                ([5, -5, 10], [105, 100, 10], "No valid peer order"),  # disconnected cycle
                ([5, -5, 10, 0], [5, 0, 10, 0], None),
                ([None, 5], [None, 5], None),
                ([None, 5], [0, 5], "Invalid NULL"),
                ([None, 5], [5, 5], None),
                ([5, 5], [5, 10], None),
            ]:
                with self.subTest(key=key, amounts=amounts, totals=totals):
                    def row(i, value, total):
                        prefix = f"{i}, " if key == "pk" else ""
                        return f"({prefix}1, TIMESTAMP '2024-01-01', {value}, {total})".replace("None", "NULL")
                    rows = ", ".join(row(i, a, t) for i, (a, t) in enumerate(zip(amounts, totals)))
                    sql = "\n".join([(ROOT / "prepare_data/syn" / key / "setup.sql").read_text(),
                                     "DELETE FROM transactions;", setup.read_text(),
                                     f"INSERT INTO mv VALUES {rows};",
                                     "INSERT INTO transactions SELECT * EXCLUDE (window_sum) FROM mv;",
                                     (query / "verify.sql").read_text()])
                    if error:
                        with self.assertRaisesRegex(AssertionError, error):
                            duckdb(sql)
                    else:
                        self.assertEqual(duckdb(sql), "PASS")

    @unittest.skipUnless(all((ROOT / "data/sf3" / f"Batch{i}/CashTransaction.txt").exists()
                             for i in [1, 2, 3]), "requires TPC-DI SF3")
    def test_tpcdi_batches_match(self):
        self.assertEqual(self.compare_inputs("tpcdi", [2, 3]), ["0", "PASS", "PASS"])

    def test_pk_retractions_and_timestamp_changes(self):
        query = ROOT / "window_sum"
        for method in sorted((query / "maintenance").glob("*.sql")):
            with self.subTest(method=method.name):
                sql = [(ROOT / "prepare_data/syn/pk/setup.sql").read_text(),
                       (query / "setup.sql").read_text(), (ROOT / "snapshot.sql").read_text(),
                       """DELETE FROM transactions WHERE id = 2;
                          UPDATE transactions SET ts = TIMESTAMP '2024-01-01 00:00:01' WHERE id = 4;
                          UPDATE transactions SET account_id = 2 WHERE id = 3;
                          INSERT INTO transactions VALUES (99, 2, TIMESTAMP '2024-01-01 00:00:07', -3);"""]
                if method.stem != "full_recompute":
                    sql.append((query / "delta.sql").read_text())
                sql.extend([method.read_text(), (query / "verify.sql").read_text()])
                self.assertEqual(duckdb("\n".join(sql)), "PASS")
