#!/usr/bin/env python3
import argparse
from pathlib import Path
import random
import re
import shutil
import statistics
import subprocess

HERE = Path(__file__).resolve().parent


def timed_sql(sql, marker="REFRESH"):
    return (f"SELECT '{marker}_BEGIN', epoch_us(get_current_timestamp());\n"
            + sql + f"\nSELECT '{marker}_END', epoch_us(get_current_timestamp());\n")


def elapsed_ms(output, marker="REFRESH"):
    begin = re.search(rf"^{marker}_BEGIN\|(\d+)$", output, re.M)
    end = re.search(rf"^{marker}_END\|(\d+)$", output, re.M)
    if begin is None or end is None:
        raise RuntimeError(f"Missing timing markers:\n{output}")
    return (int(end[1]) - int(begin[1])) / 1000


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--query", default="window", metavar="FOLDER",
                        help="Query folder, absolute or relative to this project (default: window)")
    parser.add_argument("--repeats", type=int, default=5)
    parser.add_argument("--data", default="syn", metavar="FOLDER",
                        help="Data folder under prepare_data/; with --tpcdi, "
                             "amount_updates uses Batch1 plus artificial updates")
    parser.add_argument("--rows", type=int, default=10000,
                        help="Synthetic source rows for --data amount_updates (default: 10000)")
    parser.add_argument("--changes", type=int, default=10,
                        help="Updated rows per artificial batch for --data amount_updates (default: 10)")
    parser.add_argument("--batches", type=int, default=1,
                        help="Artificial change batches (default: 1)")
    parser.add_argument("--preceding", type=int, default=2,
                        help="frame_preceding for configurable ROWS workloads (default: 2)")
    parser.add_argument("--tpcdi", action="store_true",
                        help="Use TPC-DI data; --data amount_updates initializes from Batch1 only")
    parser.add_argument("--sf", type=int,
                        help="TPC-DI scale factor; reads data/sfN (default: 3 with --tpcdi)")
    args = parser.parse_args()
    tpcdi_amount_updates = args.tpcdi and args.data == "amount_updates"
    workload_dir = (HERE / Path(args.query).expanduser()).resolve()
    for filename in ("setup.sql", "delta.sql", "verify.sql"):
        if not (workload_dir / filename).is_file():
            parser.error(f"Missing query file: {workload_dir / filename}")
    methods = sorted((workload_dir / "maintenance").glob("*.sql"))
    if not methods:
        parser.error(f"Add at least one SQL file under {workload_dir / 'maintenance'}")
    cli = shutil.which("duckdb")
    if not cli:
        parser.error("DuckDB CLI not found; make sure duckdb is available in PATH")
    if args.repeats < 1:
        parser.error("--repeats must be positive")
    if args.rows < 1 or args.changes < 1 or (not args.tpcdi and args.changes > args.rows):
        parser.error("Require positive rows/changes, and changes <= rows for synthetic input")
    if args.batches < 1 or args.preceding < 0:
        parser.error("Require positive batches and non-negative preceding")
    if args.tpcdi and not tpcdi_amount_updates and (args.data != "syn" or args.batches != 1):
        parser.error("With --tpcdi, --data amount_updates selects artificial updates; otherwise use native batches")
    if args.sf is not None:
        if not args.tpcdi:
            parser.error("--sf requires --tpcdi")
        if args.sf < 3:
            parser.error("--sf must be at least 3")

    if args.tpcdi:
        sf = args.sf if args.sf is not None else 3
        data_dir = HERE / "data" / f"sf{sf}"
        for batch in ((1,) if tpcdi_amount_updates else (1, 2, 3)):
            source = data_dir / f"Batch{batch}" / "CashTransaction.txt"
            if not source.is_file() or source.stat().st_size == 0:
                parser.error(f"Missing or empty TPC-DI source: {source}")
        path_sql = str(data_dir).replace("'", "''")
        setup = f"SET VARIABLE tpcdi_dir = '{path_sql}';\n"
        if tpcdi_amount_updates:
            setup += f"SET VARIABLE amount_updates = {args.changes};\n"
            setup += (HERE / "prepare_data/tpcdi/setup_batch1.sql").read_text()
            changes = (HERE / "prepare_data/amount_updates/insert.sql").read_text()
        else:
            setup += (HERE / "prepare_data/tpcdi/setup.sql").read_text()
            batches = [
                (f"Batch{batch}", f"SET VARIABLE tpcdi_batch = {batch};\n"
                 + (HERE / "prepare_data/tpcdi/insert.sql").read_text())
                for batch in (2, 3)
            ]
    else:
        source_dir = (HERE / "prepare_data" / args.data).resolve()
        for filename in ("setup.sql", "insert.sql"):
            if not (source_dir / filename).is_file():
                parser.error(f"Missing data file: {source_dir / filename}")
        setup = (f"SET VARIABLE benchmark_rows = {args.rows};\n"
                 f"SET VARIABLE amount_updates = {args.changes};\n")
        setup += (source_dir / "setup.sql").read_text()
        changes = (source_dir / "insert.sql").read_text()

    if not args.tpcdi or tpcdi_amount_updates:
        batches = [
            (f"update{batch}" if tpcdi_amount_updates else
             "synthetic" if args.batches == 1 else f"batch{batch}",
             f"SET VARIABLE benchmark_batch = {batch};\n" + changes)
            for batch in range(1, args.batches + 1)
        ]

    setup += (f"\nSET VARIABLE frame_preceding = {args.preceding};\n"
              + (workload_dir / "setup.sql").read_text())

    print(subprocess.check_output([cli, "-version"], text=True).strip())

    if args.tpcdi:
        print(f"TPC-DI CashTransaction (SF{sf}): {data_dir}")
        if tpcdi_amount_updates:
            print(f"Batch1 initializes the MV; {args.batches} artificial amount-update batch(es), "
                  f"{args.changes} rows each. Batch2/3 are not used; --rows is ignored.")
        else:
            print("Batch1 initializes the MV; Batch2 and Batch3 are applied in sequence.")

    title = {"window": "Running-window MV",
             "aggregate": "Grouped SUM MV (GROUP BY id, account)"}.get(
                 workload_dir.name, f"MV query: {workload_dir.name}")
    run_workload(cli, setup, batches, methods, workload_dir, args.repeats, args.tpcdi, title)


def run_workload(cli, setup, batches, methods, workload_dir, repeats, tpcdi, title):
    print(f"\n{title}", flush=True)
    samples = {(batch, method.stem): [] for batch, _ in batches for method in methods}
    rng = random.Random(42)
    for repeat in range(repeats + 1):
        order = list(methods)
        rng.shuffle(order)

        for method in order:
            sql = setup + "\n"
            maintenance = method.read_text()
            for batch, changes in batches:
                sql += (HERE / "snapshot.sql").read_text() + "\n"
                sql += changes + "\n"
                if method.stem != "full_recompute":
                    sql += (workload_dir / "delta.sql").read_text() + "\n"
                sql += timed_sql(maintenance, marker=f"REFRESH_{batch}")
                sql += (workload_dir / "verify.sql").read_text() + "\n"
                sql += "DROP TABLE sales_before;\n"
            result = subprocess.run(
                [cli, "-no-init", "-bail", "-list", "-noheader", ":memory:"],
                input=sql, text=True, capture_output=True, cwd=HERE,
            )

            if result.returncode or len(re.findall(r"^PASS$", result.stdout, re.M)) != len(batches):
                raise RuntimeError(f"{method.name} failed:\n{result.stdout}\n{result.stderr}")

            for batch, _ in batches:
                refresh = elapsed_ms(result.stdout, marker=f"REFRESH_{batch}")
                if repeat:
                    samples[batch, method.stem].append(refresh)
                label = "warmup" if repeat == 0 else f"run {repeat}"
                batch_label = f"{batch} " if tpcdi or len(batches) > 1 else ""
                print(f"{label:7s} {batch_label}{method.stem:12s} refresh={refresh:.3f} ms  PASS", flush=True)

    print("\nMedian maintenance time:")
    headers = ["Method"] + [f"{batch} (ms)" if tpcdi or len(batches) > 1 else "Refresh (ms)"
                            for batch, _ in batches]
    rows = [[method.stem] + [f"{statistics.median(samples[batch, method.stem]):.3f}"
                            for batch, _ in batches] for method in methods]
    widths = [max(len(cell) for cell in column) for column in zip(headers, *rows)]
    border = "+-" + "-+-".join("-" * width for width in widths) + "-+"
    print(border)
    print("| " + " | ".join(cell.ljust(width) for cell, width in zip(headers, widths)) + " |")
    print(border)
    for row in rows:
        cells = [row[0].ljust(widths[0])] + [cell.rjust(width)
                  for cell, width in zip(row[1:], widths[1:])]
        print("| " + " | ".join(cells) + " |")
    print(border)


if __name__ == "__main__":
    main()
