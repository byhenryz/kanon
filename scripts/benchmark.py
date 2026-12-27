#!/usr/bin/env python3
"""Measure the Native CLI on fixed synthetic mixed tables."""

import argparse
import csv
import json
import os
from pathlib import Path
import random
from statistics import median
import subprocess
import tempfile
from time import perf_counter_ns

ROOT = Path(__file__).resolve().parents[1]
SIZES = (100, 1_000, 5_000)
SEED = 20261130
AREAS = ("东一", "东二", "西一", "西二")


def resolve_default_binary():
    for rel in (
        "_build/native/release/build/cmd/main/main.exe",
        "_build/native/debug/build/cmd/main/main.exe",
    ):
        cand = ROOT / rel
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand
    return ROOT / "_build/native/release/build/cmd/main/main.exe"


def write_fixture(folder, size):
    schema = folder / "schema.json"
    source = folder / "source.csv"
    columns = [
        {"name": "id", "role": "direct_id"},
        {"name": "age", "role": "numeric_qid", "decimals": 0},
        {"name": "score", "role": "numeric_qid", "decimals": 2},
        {"name": "area", "role": "categorical_qid", "parent": {
            "*": None, "东": "*", "西": "*",
            "东一": "东", "东二": "东", "西一": "西", "西二": "西",
        }},
        {"name": "condition", "role": "categorical_sensitive"},
        {"name": "note", "role": "ignore"},
    ]
    schema.write_text(json.dumps({"columns": columns}), encoding="utf-8")
    rng = random.Random(SEED + size)
    scores = list(range(size))
    rng.shuffle(scores)
    with source.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow([column["name"] for column in columns])
        for row, score in enumerate(scores):
            writer.writerow([
                row, rng.randrange(18, 81), f"{score // 100}.{score % 100:02d}",
                rng.choice(AREAS), rng.choice(("A", "B", "C", "D")), f"记录{row}",
            ])
    return source, schema


def measure(binary, args, repeats, expected_exit):
    command = [str(binary), *map(str, args)]
    samples = []
    report = None
    for trial in range(repeats + 1):
        start = perf_counter_ns()
        result = subprocess.run(command, capture_output=True, timeout=60)
        elapsed = perf_counter_ns() - start
        if result.returncode != expected_exit:
            detail = result.stderr.decode("utf-8", errors="replace").strip()
            raise RuntimeError(f"{args[0]}: expected exit {expected_exit}, got {result.returncode}: {detail}")
        received = json.loads(result.stdout)
        if report is not None and received != report:
            raise RuntimeError(f"{args[0]}: report changed between repetitions")
        report = received
        if trial:
            samples.append(elapsed)
    return median(samples) / 1e9, report


def print_result(size, label, measurement):
    seconds, report = measurement
    loss = "-" if report["ncp"] is None else f"{report['ncp']:.6f}"
    print(f"| {size:,} | {label} | {seconds * 1000:.2f} | {size / seconds:,.0f} | {loss} | {report['dm']:,} |")


def benchmark_size(binary, folder, size, repeats):
    source, schema = write_fixture(folder, size)
    options = ["--schema", schema, "--k", 5, "--distinct-l", 2, "--t-closeness", 0.35, "--json"]
    # Every source score is unique, so auditing the raw table exits 1.
    audited = measure(binary, ["audit", source, *options], repeats, expected_exit=1)
    print_result(size, "audit (raw)", audited)
    for mode, flag in (("Strict", []), ("Relaxed", ["--relaxed"])):
        output = folder / f"{mode}.csv"
        anonymized = measure(
            binary, ["anonymize", source, *options, *flag, "--out", output],
            repeats, expected_exit=0,
        )
        verified = measure(
            binary, ["verify", source, output, *options], repeats, expected_exit=0,
        )
        if anonymized[1] != verified[1] or not verified[1]["compliant"]:
            raise RuntimeError(f"{size} rows, {mode}: independent verification disagrees")
        print_result(size, f"anonymize ({mode})", anonymized)
        print_result(size, f"verify ({mode})", verified)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=None)
    parser.add_argument("--repeats", type=int, default=5, help="timed trials per command after one warmup")
    options = parser.parse_args()
    if options.repeats < 1:
        parser.error("--repeats must be at least 1")
    binary = (options.binary if options.binary is not None else resolve_default_binary()).resolve()
    if not binary.is_file():
        parser.error("build with moon build --target native --release, or pass --binary")
    print(f"Seed: {SEED} + row count; median of {options.repeats} trials after one warmup.")
    print("| Rows | Command | Median (ms) | Rows/s | NCP | DM |")
    print("| ---: | --- | ---: | ---: | ---: | ---: |")
    with tempfile.TemporaryDirectory(prefix="kanon-benchmark-") as temp:
        for size in SIZES:
            benchmark_size(binary, Path(temp), size, options.repeats)


if __name__ == "__main__":
    main()
