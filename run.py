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


DATA = HERE / "prepare_data"


def select_input(parser, args, folder):
    """Normalize legacy flags, then select source, schema and workload independently."""
    if args.data in ("syn_pk", "syn_dup", "amount_updates"):
        legacy_key = {"syn_pk": "pk", "syn_dup": "no-pk"}.get(args.data)
        legacy_workload = {"syn_dup": "duplicates", "amount_updates": "amount_updates"}.get(args.data)
        if legacy_key and args.key and args.key != legacy_key:
            parser.error(f"--data {args.data} requires --key {legacy_key}")
        if legacy_workload and args.workload and args.workload != legacy_workload:
            parser.error(f"--data {args.data} conflicts with --workload {args.workload}")
        if args.tpcdi and legacy_key:
            parser.error(f"--data {args.data} is synthetic only")
        args.key = args.key or legacy_key
        args.workload = args.workload or legacy_workload
        args.data = "syn"

    if args.tpcdi:
        if args.data not in ("syn", "tpcdi"):
            parser.error("--tpcdi conflicts with the selected data source")
        args.data = "tpcdi"
    args.tpcdi = args.data == "tpcdi"
    args.workload = args.workload or "default"
    if args.workload in ("duplicates", "nulls"):
        required = "no-pk" if args.workload == "duplicates" else "pk"
        if args.data != "syn" or args.key not in (None, required):
            parser.error(f"--workload {args.workload} requires --data syn --key {required}")
        return required
    if args.data not in ("syn", "tpcdi"):
        if args.workload != "default":
            parser.error("Use --workload default with a custom data folder")
        return args.key
    if args.key:
        return args.key
    if args.workload == "amount_updates" and not any((folder / k).is_dir() for k in ("pk", "no_pk")):
        return None  # Preserve the original unpartitioned segment-tree fixtures.
    if args.data == "syn" and args.workload == "default" and (folder / "no_pk").is_dir():
        return "no-pk"
    return "pk"


def read_sql(parser, path):
    if not path.is_file():
        parser.error(f"Missing data file: {path}")
    return path.read_text() + "\n"


def prepare_input(parser, args, key):
    updates = args.workload == "amount_updates"
    setup = (f"SET VARIABLE benchmark_rows = {args.rows};\n"
             f"SET VARIABLE amount_updates = {args.changes};\n")
    folder = (DATA / args.data).resolve()
    if key:
        variant = folder / key.replace("-", "_")
        if args.data in ("syn", "tpcdi") or variant.is_dir():
            folder = variant

    if args.tpcdi:
        sf = args.sf if args.sf is not None else 3
        data_dir = HERE / "data" / f"sf{sf}"
        for batch in ((1,) if updates else (1, 2, 3)):
            source = data_dir / f"Batch{batch}" / "CashTransaction.txt"
            if not source.is_file() or source.stat().st_size == 0:
                parser.error(f"Missing or empty TPC-DI source: {source}")
        print(f"TPC-DI CashTransaction (SF{sf}): {data_dir}")
        path_sql = str(data_dir).replace("'", "''")
        setup += f"SET VARIABLE tpcdi_dir = '{path_sql}';\n"
        if not updates:
            setup += read_sql(parser, folder / "setup.sql")
            changes = read_sql(parser, folder / "insert.sql")
            return setup, [(f"Batch{b}", f"SET VARIABLE tpcdi_batch = {b};\n" + changes)
                           for b in (2, 3)]
        print("Batch1 only, with artificial amount updates. --rows is ignored.")

    if updates:
        update_dir = DATA / "amount_updates"
        if key:
            # Load only Batch1, without using future transactions to assign IDs.
            initial = DATA / "tpcdi/no_pk/setup.sql" if args.tpcdi else update_dir / "partitioned_setup.sql"
            setup += read_sql(parser, initial)
            if key == "pk":
                setup += read_sql(parser, update_dir / "partitioned_pk.sql")
            changes = read_sql(parser, update_dir / "partitioned_update.sql")
        else:
            initial = DATA / "tpcdi/pk/setup_batch1.sql" if args.tpcdi else update_dir / "setup.sql"
            setup += read_sql(parser, initial)
            changes = read_sql(parser, update_dir / "insert.sql")
        setup += "SELECT IF(count(*) >= getvariable('amount_updates'), true, error('--changes exceeds available rows')) FROM sales;\n"
    else:
        if args.workload == "duplicates":
            folder /= "duplicates"
        initial = "setup_null.sql" if args.workload == "nulls" else "setup.sql"
        setup += read_sql(parser, folder / initial)
        changes = read_sql(parser, folder / "insert.sql")

    batches = []
    for b in range(1, args.batches + 1):
        label = f"update{b}" if args.tpcdi else "synthetic" if args.batches == 1 else f"batch{b}"
        batches.append((label, f"SET VARIABLE benchmark_batch = {b};\n" + changes))
    return setup, batches


def query_files(parser, folder, key):
    """Resolve shared query files and discover methods independently per schema."""
    variant = folder / key.replace("-", "_") if key else folder
    if key == "pk" and not variant.is_dir():
        variant = folder  # Original layout uses the root for PK SQL.
    if not variant.is_dir():
        parser.error(f"Missing query folder: {variant}. Add setup.sql and maintenance SQL there.")

    files = {}
    for name in ("setup", "delta", "verify"):
        path = variant / f"{name}.sql"
        if not path.is_file() and (name != "setup" or key != "no-pk"):
            path = folder / f"{name}.sql"
        if not path.is_file():
            parser.error(f"Missing query file: {path}")
        files[name] = path

    methods = {p.stem: p for p in (variant / "maintenance").glob("*.sql")}
    if variant != folder:
        # Also accept the original flat no_pk/<method>.sql layout.
        for path in variant.glob("*.sql"):
            if path.stem in files:
                continue
            if path.stem in methods:
                parser.error(f"Duplicate method: {path} and {methods[path.stem]}")
            methods[path.stem] = path
        baseline = folder / "maintenance/full_recompute.sql"
        if baseline.is_file():
            methods.setdefault(baseline.stem, baseline)
    if not methods:
        parser.error(f"Add at least one SQL file under {variant / 'maintenance'}")
    return files, [methods[name] for name in sorted(methods)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--query", default="window_sum", metavar="FOLDER",
                        help="Query folder, absolute or relative to this project (default: window_sum)")
    parser.add_argument("--key", choices=("pk", "no-pk"),
                        help="Input schema: unique id PRIMARY KEY or nonunique ts without an id")
    parser.add_argument("--repeats", type=int, default=5)
    parser.add_argument("--data", default="syn", metavar="SOURCE",
                        help="syn (default), tpcdi, or a folder under prepare_data/")
    parser.add_argument("--workload", choices=("default", "duplicates", "nulls", "amount_updates"),
                        help="Change scenario (default: native batches or synthetic example)")
    parser.add_argument("--rows", type=int, default=10000,
                        help="Synthetic source rows for --workload amount_updates (default: 10000)")
    parser.add_argument("--changes", type=int, default=10,
                        help="Updated rows per artificial batch for --workload amount_updates (default: 10)")
    parser.add_argument("--batches", type=int, default=1,
                        help="Artificial change batches (default: 1)")
    parser.add_argument("--preceding", type=int, default=2,
                        help="frame_preceding for configurable ROWS workloads (default: 2)")
    parser.add_argument("--tpcdi", action="store_true",
                        help="Alias for --data tpcdi")
    parser.add_argument("--sf", type=int,
                        help="TPC-DI scale factor; reads data/sfN (default: 3 with --data tpcdi)")
    args = parser.parse_args()
    workload_dir = (HERE / Path(args.query).expanduser()).resolve()
    key = select_input(parser, args, workload_dir)
    print(f"Data: {args.data} | key: {key or 'original'} | workload: {args.workload}")
    files, methods = query_files(parser, workload_dir, key)
    if key:
        print("Input:", "sales(id PRIMARY KEY, account, amount)" if key == "pk"
              else "sales(ts, account, amount) without a primary key")
        print("Selected methods:", ", ".join(m.stem for m in methods))
    cli = shutil.which("duckdb")
    if not cli:
        parser.error("DuckDB CLI not found; make sure duckdb is available in PATH")
    if args.repeats < 1:
        parser.error("--repeats must be positive")
    if args.rows < 1 or args.changes < 1:
        parser.error("Require positive rows and changes")
    if args.workload == "amount_updates" and not args.tpcdi and args.changes > args.rows:
        parser.error("--changes cannot exceed --rows")
    if args.batches < 1 or args.preceding < 0:
        parser.error("Require positive batches and non-negative preceding")
    if args.tpcdi and args.workload == "default" and args.batches != 1:
        parser.error("Native TPC-DI always applies Batch2 and Batch3. Omit --batches.")
    if args.sf is not None and (not args.tpcdi or args.sf < 3):
        parser.error("--sf requires --data tpcdi and a scale factor of at least 3")

    setup, batches = prepare_input(parser, args, key)
    setup += (f"\nSET VARIABLE frame_preceding = {args.preceding};\n"
              + files["setup"].read_text())

    print(subprocess.check_output([cli, "-version"], text=True).strip())
    run_workload(cli, setup, batches, methods, files, args.repeats, args.tpcdi, workload_dir.name)


def run_workload(cli, setup, batches, methods, files, repeats, tpcdi, query):
    title = f"MV query: {query}"
    snapshot = (HERE / "snapshot.sql").read_text()
    delta = files["delta"].read_text()
    verify = files["verify"].read_text()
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
                sql += snapshot + "\n"
                sql += changes + "\n"
                if method.stem != "full_recompute":
                    sql += delta + "\n"
                sql += timed_sql(maintenance, marker=f"REFRESH_{batch}")
                sql += verify + "\n"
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
