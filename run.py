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
OPERATIONS = ("insert_arbitrary", "update", "remove_arbitrary", "remove_last")
WORKLOADS = (*OPERATIONS, "mix")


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


def operation_counts(workload, changes, batch):
    if workload != "mix":
        return {workload: changes}
    # Rotate the remainder across batches, including batches smaller than four.
    base, extra = divmod(changes, len(OPERATIONS))
    counts = dict.fromkeys(OPERATIONS, base)
    for i in range(extra):
        counts[OPERATIONS[((batch - 1) * extra + i) % len(OPERATIONS)]] += 1
    return counts


def change_batches(parser, args, key):
    directory = DATA / "workloads"
    batches = []
    remaining = args.rows
    for b in range(1, args.batches + 1):
        counts = operation_counts(args.workload, args.changes, b)
        deletes = counts.get("remove_last", 0) + counts.get("remove_arbitrary", 0)
        inserts = counts.get("insert_arbitrary", 0)
        required = deletes + max(counts.get("update", 0), int(inserts > 0))
        if not args.tpcdi and remaining < required:
            parser.error(f"Batch {b} needs {required} rows but only {remaining} remain")
        remaining += inserts - deletes
        sql = [f"SET VARIABLE benchmark_batch = {b};",
               f"SELECT IF(count(*) >= {required}, true, "
               f"error('Batch {b} needs at least {required} remaining rows')) FROM transactions;"]
        # Delete first, update survivors, then insert. No row is mutated twice.
        for op in ("remove_last", "remove_arbitrary", "update", "insert_arbitrary"):
            if not counts.get(op):
                continue
            sql.append(f"SET VARIABLE operation_count = {counts[op]};")
            sql.append(read_sql(parser, directory / f"{op}.sql"))
            if op == "insert_arbitrary":
                sql.append(read_sql(parser, directory / ("insert_pk.sql" if key == "pk" else "insert_no_pk.sql")))
        print(f"Batch {b}:", ", ".join(f"{op}={n}" for op, n in counts.items() if n))
        batches.append((f"batch{b}", "\n".join(sql) + "\n"))
    return batches


def prepare_input(parser, args, key):
    artificial = args.workload in WORKLOADS or args.workload == "amount_updates"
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
        for batch in ((1,) if artificial else (1, 2, 3)):
            source = data_dir / f"Batch{batch}" / "CashTransaction.txt"
            if not source.is_file() or source.stat().st_size == 0:
                parser.error(f"Missing or empty TPC-DI source: {source}")
        print(f"TPC-DI CashTransaction (SF{sf}): {data_dir}")
        path_sql = str(data_dir).replace("'", "''")
        setup += f"SET VARIABLE tpcdi_dir = '{path_sql}';\n"
        if not artificial:
            setup += read_sql(parser, folder / "setup.sql")
            changes = read_sql(parser, folder / "insert.sql")
            return setup, [(f"Batch{b}", f"SET VARIABLE tpcdi_batch = {b};\n" + changes)
                           for b in (2, 3)]
        print("Batch1 only, with artificial changes. --rows is ignored.")

    if artificial:
        update_dir = DATA / "amount_updates"
        if args.tpcdi:
            variant = "no_pk" if key == "no-pk" else "pk"
            setup += read_sql(parser, DATA / "tpcdi" / variant / "setup.sql")
        elif key:
            initial = (DATA / "workloads/setup.sql" if args.workload in WORKLOADS
                       else update_dir / "partitioned_setup.sql")
            setup += read_sql(parser, initial)
            if key == "pk":
                setup += read_sql(parser, update_dir / "partitioned_pk.sql")
        else:
            setup += read_sql(parser, update_dir / "setup.sql")
        if args.workload in WORKLOADS:
            if key == "pk" and args.workload in ("insert_arbitrary", "mix"):
                setup += "SET VARIABLE next_id = (SELECT COALESCE(MAX(id), 0) + 1 FROM transactions);\n"
            return setup, change_batches(parser, args, key)
        changes = read_sql(parser, update_dir / ("partitioned_update.sql" if key else "insert.sql"))
        setup += "SELECT IF(count(*) >= getvariable('amount_updates'), true, error('--changes exceeds available rows')) FROM transactions;\n"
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
    parser.add_argument("--workload", choices=("default", "duplicates", "nulls", "amount_updates", *WORKLOADS),
                        help="Change scenario (default: native batches or synthetic example)")
    parser.add_argument("--rows", type=int, default=10000,
                        help="Initial synthetic rows for artificial changes (default: 10000)")
    parser.add_argument("--changes", type=int, default=10,
                        help="Total operations per artificial batch (default: 10)")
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
    print(f"Data: {args.data} | key: {key or 'pk'} | workload: {args.workload}")
    files, methods = query_files(parser, workload_dir, key)
    if args.data in ("syn", "tpcdi"):
        identity = "" if key == "no-pk" else "id PRIMARY KEY, "
        print(f"Input: transactions({identity}account_id, ts, amount)")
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
                sql += "DROP TABLE transactions_before;\n"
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
