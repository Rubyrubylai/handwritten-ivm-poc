#!/usr/bin/env python3
import argparse
from pathlib import Path
import random
import re
import shutil
import statistics
import subprocess

HERE = Path(__file__).resolve().parent


def timed_sql(sql):
    return ("SELECT 'REFRESH_BEGIN', epoch_us(get_current_timestamp());\n"
            + sql + "\nSELECT 'REFRESH_END', epoch_us(get_current_timestamp());\n")


def elapsed_ms(output):
    begin = re.search(r"^REFRESH_BEGIN\|(\d+)$", output, re.M)
    end = re.search(r"^REFRESH_END\|(\d+)$", output, re.M)
    if begin is None or end is None:
        raise RuntimeError(f"Missing timing markers:\n{output}")
    return (int(end[1]) - int(begin[1])) / 1000


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repeats", type=int, default=5)
    args = parser.parse_args()
    cli = shutil.which("duckdb")
    if not cli:
        parser.error("DuckDB CLI not found; make sure duckdb is available in PATH")
    if args.repeats < 1:
        parser.error("--repeats must be positive")

    methods = sorted((HERE / "maintenance").glob("*.sql"))
    if not methods:
        parser.error("Add at least one handwritten maintenance/*.sql file")

    print(subprocess.check_output([cli, "-version"], text=True).strip())

    samples = {method.stem: [] for method in methods}
    rng = random.Random(42)
    for repeat in range(args.repeats + 1):
        order = list(methods)
        rng.shuffle(order)

        for method in order:
            sql = (HERE / "setup.sql").read_text() + "\n"
            sql += (HERE / "snapshot.sql").read_text() + "\n"
            sql += (HERE / "insert.sql").read_text() + "\n"
            maintenance = ((HERE / "delta.sql").read_text() + "\n"
                           + method.read_text() + "\n"
                           + (HERE / "apply.sql").read_text())
            sql += timed_sql(maintenance)
            sql += (HERE / "verify.sql").read_text()
            result = subprocess.run(
                [cli, "-no-init", "-bail", "-list", "-noheader", ":memory:"],
                input=sql, text=True, capture_output=True, cwd=HERE,
            )

            if result.returncode or not re.search(r"^PASS$", result.stdout, re.M):
                raise RuntimeError(f"{method.name} failed:\n{result.stdout}\n{result.stderr}")

            refresh = elapsed_ms(result.stdout)
            if repeat:
                samples[method.stem].append(refresh)
            label = "warmup" if repeat == 0 else f"run {repeat}"
            print(f"{label:7s} {method.stem:12s} refresh={refresh:.3f} ms  PASS", flush=True)

    print("\nMedian maintenance time:")
    for name, values in samples.items():
        print(f"{name:12s} refresh={statistics.median(values):.3f} ms")


if __name__ == "__main__":
    main()
