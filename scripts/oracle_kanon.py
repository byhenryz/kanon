#!/usr/bin/env python3
"""Run the Native CLI against independent standard-library R6 checks."""

import argparse
from collections import Counter, defaultdict
import csv
from decimal import Decimal
from fractions import Fraction
import json
import math
import os
from pathlib import Path
import random
import re
import resource
import signal
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLES = ROOT / "examples"


def resolve_default_binary():
    for rel in (
        "_build/native/release/build/cmd/main/main.exe",
        "_build/native/debug/build/cmd/main/main.exe",
    ):
        cand = ROOT / rel
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand
    return ROOT / "_build/native/release/build/cmd/main/main.exe"


def run(binary, *args, code=0, preexec_fn=None):
    result = subprocess.run(
        [str(binary), *map(str, args)], capture_output=True, text=True,
        timeout=30, encoding="utf-8", preexec_fn=preexec_fn,
    )
    if result.returncode != code:
        raise AssertionError(
            f"{args}: expected exit {code}, got {result.returncode}\n"
            f"stdout: {result.stdout}\nstderr: {result.stderr}"
        )
    return result.stdout


def medical_example(binary):
    fixture = EXAMPLES / "medical"
    report = json.loads(run(
        binary, "audit", fixture / "input.csv", "--schema", fixture / "schema.json",
        "--k", 2, "--distinct-l", 2, "--json", code=1,
    ))
    assert report["actual_k"] == report["actual_distinct_l"] == 1
    assert report["compliant"] is False and report["dm"] == 14 and report["ncp"] is None
    assert report["violations"] == [
        {"key": ["24", "500", "F"], "rows": [3], "constraints": ["k", "distinct_l"]},
        {"key": ["31", "510", "F"], "rows": [2, 5], "constraints": ["distinct_l"]},
    ]


MARK = "__SUPPRESSED__"
QID_ROLES = {"numeric_qid", "categorical_qid"}
SENSITIVE_ROLES = {"categorical_sensitive", "ordered_numeric"}
POINT = re.compile(r"[+-]?[0-9]+(?:\.[0-9]+)?")
RANGE = re.compile(r"\[([^,]+), *([^,]+)\]")
TOLERANCE = 1e-12


def read_csv(path):
    with path.open(encoding="utf-8", newline="") as stream:
        header, *rows = csv.reader(stream, strict=True)
    assert header and len(set(header)) == len(header)
    assert rows and all(len(row) == len(header) and all(row) for row in rows)
    return header, rows


def write_csv(path, header, rows):
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def scaled(text, decimals):
    assert POINT.fullmatch(text), text
    assert len(text.partition(".")[2]) <= decimals, text
    value = int(Decimal(text).scaleb(decimals))
    assert -(2**63) <= value < 2**63, text
    return value


def bounds(text, decimals):
    interval = RANGE.fullmatch(text)
    return tuple(scaled(x, decimals) for x in interval.groups()) if interval else (
        scaled(text, decimals), scaled(text, decimals)
    )


def leaves(tree, node):
    parents = {parent for parent in tree.values() if parent is not None}
    return sum(is_ancestor(tree, leaf, node) for leaf in tree.keys() - parents)


def is_ancestor(tree, original, ancestor):
    while original is not None:
        if original == ancestor:
            return True
        original = tree[original]
    return False


def entropy(counts):
    total = sum(counts)
    return -math.fsum((count / total) * math.log(count / total) for count in counts)


def emd(local, reference, ordered):
    local_total = sum(local.values())
    global_total = sum(reference.values())
    support = sorted(reference)
    differences = [
        Fraction(local[value], local_total) - Fraction(reference[value], global_total)
        for value in support
    ]
    if not ordered:
        return float(sum(map(abs, differences)) / 2)
    if len(support) == 1:
        return 0.0
    prefix = Fraction(0)
    distance = Fraction(0)
    for difference in differences[:-1]:
        prefix += difference
        distance += abs(prefix)
    return float(distance / (len(support) - 1))


def independent_report(original, candidate, schema_path, target):
    columns = {col["name"]: col for col in json.loads(schema_path.read_text())["columns"]}
    original_header, source_rows = read_csv(original)
    header, out_rows = read_csv(candidate)
    assert set(original_header) == columns.keys()
    assert header == [name for name in original_header if columns[name]["role"] != "direct_id"]
    assert len(out_rows) == len(source_rows)
    qids = [name for name in header if columns[name]["role"] in QID_ROLES]
    sensitive_name, = [name for name in header if columns[name]["role"] in SENSITIVE_ROLES]
    sensitive_role = columns[sensitive_name]
    ordered = sensitive_role["role"] == "ordered_numeric"
    domains = {}
    for name in qids:
        col = columns[name]
        if col["role"] == "numeric_qid":
            index = original_header.index(name)
            values = [scaled(row[index], col["decimals"]) for row in source_rows]
            domains[name] = min(values), max(values)
    groups = defaultdict(list)
    suppressed = 0
    loss = Fraction(0)
    retained_values = []
    for source, output in zip(source_rows, out_rows):
        if MARK in output:
            assert all(value == MARK for value in output)
            suppressed += 1
            loss += len(qids)
            continue
        original_row = dict(zip(original_header, source))
        candidate_row = dict(zip(header, output))
        key = []
        for name in header:
            col = columns[name]
            value = candidate_row[name]
            original_value = original_row[name]
            if col["role"] == "numeric_qid":
                low, high = bounds(value, col["decimals"])
                domain_low, domain_high = domains[name]
                assert domain_low <= low <= scaled(original_value, col["decimals"]) <= high <= domain_high
                loss += Fraction(high - low, domain_high - domain_low) if domain_high > domain_low else 0
                key.append((low, high))
            elif col["role"] == "categorical_qid":
                tree = col["parent"]
                assert value in tree and is_ancestor(tree, original_value, value)
                total_leaves = leaves(tree, "*")
                loss += Fraction(leaves(tree, value) - 1, total_leaves - 1) if total_leaves > 1 else 0
                key.append(value)
            else:
                assert value == original_value, (name, value, original_value)
        sensitive = candidate_row[sensitive_name]
        if ordered:
            sensitive = scaled(sensitive, sensitive_role["decimals"])
        retained_values.append(sensitive)
        groups[tuple(key)].append(sensitive)
    assert groups
    assert suppressed <= target.get("--max-suppression", 0)
    reference = Counter(retained_values)
    class_sizes = [len(values) for values in groups.values()]
    local_counts = [Counter(values) for values in groups.values()]
    minimum_h = min(entropy(counts.values()) for counts in local_counts)
    actual_k = min(class_sizes)
    actual_distinct = min(map(len, local_counts))
    actual_t = max(emd(local, reference, ordered) for local in local_counts)
    assert actual_k >= target["--k"]
    assert actual_distinct >= target.get("--distinct-l", 1)
    assert minimum_h >= math.log(target.get("--entropy-l", 1)) - TOLERANCE
    assert actual_t <= target.get("--t-closeness", 1) + TOLERANCE
    return {
        "compliant": True,
        "actual_k": actual_k,
        "actual_distinct_l": actual_distinct,
        "actual_entropy_l": math.exp(minimum_h),
        "actual_t_closeness": actual_t,
        "suppressed": suppressed,
        "ncp": float(loss / (len(source_rows) * len(qids))),
        "dm": sum(size**2 for size in class_sizes) + suppressed * len(source_rows),
    }


def compare_reports(expected, observed, maxima, *, audit=False):
    assert observed["compliant"] is expected["compliant"]
    assert not observed["over_budget"] and not observed["no_retained"] and observed["violations"] == []
    for field in ("actual_k", "actual_distinct_l", "suppressed", "dm"):
        assert type(observed[field]) is int and observed[field] == expected[field], (field, observed, expected)
    for field in ("actual_entropy_l", "actual_t_closeness", "ncp"):
        if field == "ncp" and audit:
            assert observed[field] is None
            continue
        error = abs(expected[field] - observed[field])
        assert error < TOLERANCE, (field, error, expected, observed)
        maxima[field] = max(maxima[field], error)


def arguments(schema, target):
    return ["--schema", schema, "--json", *[item for pair in target.items() for item in pair]]


def large_case(index, folder):
    rng = random.Random(20261130 + index)
    size = 50 + round(450 * index / 29)
    ordered = index % 2 == 1
    relaxed = index % 4 >= 2
    tree = {"*": None, "east": "*", "west": "*", "a": "east", "b": "east", "c": "west", "d": "west"}
    cols = [
        {"name": "id", "role": "direct_id"},
        {"name": "age", "role": "numeric_qid", "decimals": 1},
        {"name": "area", "role": "categorical_qid", "parent": tree},
        {"name": "s", "role": "ordered_numeric", "decimals": 1} if ordered else
        {"name": "s", "role": "categorical_sensitive"},
        {"name": "note", "role": "ignore"},
    ]
    extras = [
        {"name": "score", "role": "numeric_qid", "decimals": 2},
        {"name": "occupation", "role": "categorical_qid", "parent": tree},
        {"name": "source", "role": "ignore"},
    ][:3 if index == 29 else index % 4]
    cols += extras
    target = {
        "--k": 3 + index % 5, "--distinct-l": 2 + index % 2,
        "--entropy-l": 1.3 + 0.1 * (index % 4),
        "--t-closeness": (0.0, 0.12, 0.4)[index % 3],
    }
    expected_removed = 0
    if index % 5 == 0:
        majority = size // 2 + 2
        minority = size - majority
        values = [0] * majority + [1] * minority
        rng.shuffle(values)
        threshold = math.exp((entropy([majority - 1, minority]) + entropy([majority - 2, minority])) / 2)
        target.update({"--distinct-l": 2, "--entropy-l": threshold, "--max-suppression": 3})
        expected_removed = 2
    else:
        values = [row % 4 for row in range(size)]
        rng.shuffle(values)
    rows = []
    for row, value in enumerate(values):
        labels = ["-3", "+0.0", "003.0", "100.0"] if ordered else ["A", "B", "C", "D"]
        ranked = labels[value]
        if ordered and value == 2 and row % 2:
            ranked = "3"
        fields = [
            f"id-{row}", f"{rng.randint(-50, 100) / 10:.1f}",
            rng.choice(["a", "b", "c", "d", "east", "*"]), ranked, f"记录-{row}",
        ]
        fields += [f"{rng.randint(0, 9999) / 100:.2f}", rng.choice(["a", "b", "c", "d"]), "synthetic"][:len(extras)]
        rows.append(fields)
    source = folder / "source.csv"
    schema = folder / "schema.json"
    schema.write_text(json.dumps({"columns": cols}), encoding="utf-8")
    write_csv(source, [col["name"] for col in cols], rows)
    return source, schema, target, relaxed, expected_removed


def compare_large_tables(binary, folder):
    maxima = defaultdict(float)
    suppression_cases = 0
    nonzero_distances = 0
    candidate = folder / "candidate.csv"
    configurations = set()
    dimensions = []
    for index in range(30):
        source, schema, target, relaxed, removed = large_case(index, folder)
        configurations.add(("ordered_numeric" if index % 2 else "categorical_sensitive", relaxed))
        header, rows = read_csv(source)
        dimensions.append((len(rows), len(header)))
        options = arguments(schema, target)
        mode = ["--relaxed"] if relaxed else []
        generated = json.loads(run(binary, "anonymize", source, *options, *mode, "--out", candidate))
        checked = json.loads(run(binary, "verify", source, candidate, *options))
        audited = json.loads(run(binary, "audit", candidate, *options))
        expected = independent_report(source, candidate, schema, target)
        compare_reports(expected, generated, maxima)
        compare_reports(expected, checked, maxima)
        compare_reports(expected, audited, maxima, audit=True)
        assert expected["suppressed"] == removed, (index, expected, removed)
        suppression_cases += removed > 0
        nonzero_distances += expected["actual_t_closeness"] > 0
    assert len(configurations) == 4 and suppression_cases == 6 and nonzero_distances > 0
    assert min(dimensions) == (50, 5) and max(dimensions) == (500, 8)
    assert {width for _, width in dimensions} == {5, 6, 7, 8}
    print(f"R6 oracle: 30/30 tables (50–500 rows, 5–8 columns), {suppression_cases} suppression cases.")
    print("Maximum absolute errors: " + ", ".join(f"{name}={error:.3g}" for name, error in maxima.items()))


def examples_and_errors(binary, folder):
    medical_example(binary)
    maxima = defaultdict(float)
    mixed = EXAMPLES / "mixed"
    source = mixed / "input.csv"
    schema = mixed / "schema.json"
    target = {"--k": 3, "--distinct-l": 2}
    options = arguments(schema, target)
    output = folder / "mixed.csv"
    for mode in ([], ["--relaxed"]):
        report = json.loads(run(binary, "anonymize", source, *options, *mode, "--out", output))
        expected = independent_report(source, output, schema, target)
        compare_reports(expected, report, maxima)
        assert report["dm"] == 18 and abs(report["ncp"] - 7 / 12) < TOLERANCE
        assert b'"[0,2]"' in output.read_bytes() and b"\r" not in output.read_bytes()
        verify = json.loads(run(binary, "verify", source, output, *options))
        compare_reports(expected, verify, maxima)
    alternate = folder / "with-spaces.csv"
    alternate.write_bytes(output.read_bytes().replace(b",2]", b",  2]").replace(b"\n", b"\r\n").rstrip(b"\r\n"))
    assert b",  2]" in alternate.read_bytes()
    assert json.loads(run(binary, "verify", source, alternate, *options)) == verify
    text = run(binary, "verify", source, alternate, "--schema", schema, "--k", 3)
    assert "compliant=true\n" in text and "dm=18\n" in text
    assert "kanon anonymize" in run(binary, "--help")

    closeness = EXAMPLES / "t-closeness"
    closeness_in = closeness / "input.csv"
    closeness_out = folder / "t-closeness.csv"
    closeness_schema = closeness / "schema.json"
    base = arguments(closeness_schema, {"--k": 2})
    report = json.loads(run(binary, "anonymize", closeness_in, *base, "--out", closeness_out))
    assert report["dm"] == 8 and report["actual_t_closeness"] == 0.5
    run(binary, "verify", closeness_in, closeness_out, *base, "--t-closeness", 0, code=1)
    strict_t = {"--k": 2, "--t-closeness": 0}
    zero = arguments(closeness_schema, strict_t)
    report = json.loads(run(binary, "anonymize", closeness_in, *zero, "--out", closeness_out))
    assert report["dm"] == 16 and report["actual_t_closeness"] == 0
    assert json.loads(run(binary, "verify", closeness_in, closeness_out, *zero)) == report
    compare_reports(independent_report(closeness_in, closeness_out, closeness_schema, strict_t), report, maxima)

    suppression = EXAMPLES / "suppression"
    suppression_in = suppression / "input.csv"
    suppression_schema = suppression / "schema.json"
    suppression_out = folder / "suppression.csv"
    entropy_target = {"--k": 3, "--entropy-l": 1.85}
    no_budget = arguments(suppression_schema, entropy_target)
    old_bytes = b"existing output must survive\n"
    for dest in (folder / "missing.csv", folder / "existing.csv"):
        if dest.name == "existing.csv":
            dest.write_bytes(old_bytes)
        before = dest.read_bytes() if dest.exists() else None
        run(binary, "anonymize", suppression_in, *no_budget, "--out", dest, code=1)
        assert (dest.read_bytes() if dest.exists() else None) == before
    spent = {**entropy_target, "--max-suppression": 1}
    budget = arguments(suppression_schema, spent)
    report = json.loads(run(binary, "anonymize", suppression_in, *budget, "--out", suppression_out))
    assert report["suppressed"] == 1 and report["dm"] == 13 and report["ncp"] == 0.625
    assert read_csv(suppression_out)[1][0] == [MARK] * 4
    compare_reports(independent_report(suppression_in, suppression_out, suppression_schema, spent), report, maxima)
    assert json.loads(run(binary, "verify", suppression_in, suppression_out, *budget)) == report
    run(binary, "verify", suppression_in, suppression_out, *no_budget, code=1)

    malformed_candidates(binary, folder, source, output, options)
    publication_errors(binary, folder, source, schema)
    broken_console_pipes(binary, folder, source, output, options)
    no_sensitive_cli(binary, folder)
    print("CLI fixtures: medical, mixed, t-closeness and suppression passed.")
    print("CLI failure cases: status codes, quote syntax, invalid candidates, path aliases, atomic output and broken pipes passed.")


def malformed_candidates(binary, folder, source, valid, options):
    header, rows = read_csv(valid)
    candidate = folder / "changed.csv"
    verify = (binary, "verify", source, candidate, *options)

    for field, replacement in [
        (0, "[-1,3]"), (0, "[0,9223372036854775808]"), (0, "[2,0]"),
        (0, "[1,2]"), (1, "unknown-node"), (1, "west"),
        (2, "changed"), (3, "changed"), (1, MARK),
    ]:
        edited = [row[:] for row in rows]
        edited[0][field] = replacement
        write_csv(candidate, header, edited)
        run(*verify, code=1)
        if replacement in ("unknown-node", "[2,0]", MARK):
            run(binary, "audit", candidate, *options, code=2)

    for labels, data in [
        (header, rows[:-1]),
        (["q", "cat", "s", "other"], rows),
        (["q", "cat", "s", "s"], rows),
        ([header[i] for i in (1, 0, 2, 3)], [[row[i] for i in (1, 0, 2, 3)] for row in rows]),
        (["id", *header], [[str(i), *row] for i, row in enumerate(rows)]),
        (header, [[MARK] * len(header) for _ in rows]),
    ]:
        write_csv(candidate, labels, data)
        run(*verify, code=1)

    for text in [
        b'q,cat,s,note\n"[0,2],east,A,r1\n',
        b'q,cat,s,note\n"[0,2]"extra,east,A,r1\n',
        b'q,cat,s,note\n"[0,\t2]",east,A,r1\n',
        b'q,cat,s,note\n0,"[0,2]",A,r1\n',
        b'q,cat,s,note\n[0,2],east,A,r1\n',
        b'q,cat,s,note\n0,east,A,\n',
        b'q,cat,s,note\n0,east,A,r1\n\n',
        b'q,cat,s,note\n0,east,A,r1\r',
        b'q,cat,s,note\n0,east,A\n',
        b'q,cat,s,note\n0,east,A,\xff\n',
        b'"q",cat,s,note\n0,east,A,r1\n',
    ]:
        candidate.write_bytes(text)
        run(*verify, code=2)
    candidate.unlink()
    run(*verify, code=2)
    candidate.mkdir()
    run(*verify, code=2)


def publication_errors(binary, folder, sample, sample_schema):
    # Copy fixtures so alias tests also work in a read-only checkout.
    source = folder / "protected.csv"
    schema = folder / "protected.json"
    source.write_bytes(sample.read_bytes())
    schema.write_bytes(sample_schema.read_bytes())
    options = arguments(schema, {"--k": 3, "--distinct-l": 2})
    anonymize = (binary, "anonymize", source, *options, "--out")
    for protected in (source, schema):
        before = protected.read_bytes()
        soft = folder / ("soft-" + protected.name)
        soft.symlink_to(protected.name)
        hard = folder / ("hard-" + protected.name)
        hard.hardlink_to(protected)
        path_alias = str(folder) + "/./" + protected.name
        alias_dir = folder / "directory-alias"
        if not alias_dir.exists():
            alias_dir.symlink_to(folder, target_is_directory=True)
        for alias in [protected, path_alias, soft, hard, alias_dir / protected.name]:
            run(*anonymize, alias, code=2)
            assert Path(alias).read_bytes() == before
            assert protected.read_bytes() == before
        assert soft.is_symlink() and hard.samefile(protected)

    bad_input = folder / "bad-input.csv"
    bad_schema = folder / "bad-schema.json"
    bad_schema.write_text('{"columns": [}', encoding="utf-8")
    new = folder / "failed-new.csv"
    old = folder / "failed-old.csv"
    old.write_bytes(b"PREVIOUS OUTPUT\x00")
    for dest in (new, old):
        for source_bytes in [
            b"id,q,cat,s,note\n1,too-large,a,A,r\n",
            b"id,q,cat,s,note\n1,0,unknown,A,r\n",
            b'id,q,cat,s,note\n1,"[0,1]",a,A,r\n',
        ]:
            bad_input.write_bytes(source_bytes)
            run(binary, "anonymize", bad_input, *options, "--out", dest, code=2)
        run(binary, "anonymize", source, "--schema", bad_schema, "--k", 3, "--out", dest, code=2)
        run(*anonymize, dest, "--k", 1, code=2)
        run(*anonymize, dest, preexec_fn=limit_output_size, code=2)
        assert not list(folder.glob(".kanon-*"))
        assert not new.exists() and old.read_bytes() == b"PREVIOUS OUTPUT\x00"
    run(*anonymize, folder / "missing-parent" / "file.csv", code=2)
    run(*anonymize, folder, code=2)
    assert not (folder / "missing-parent").exists()
    for args in [
        ["audit", source, "--schema", schema],
        ["audit", source, "--k", 3],
        ["audit", source, "--schema", schema, "--k", 0],
        ["audit", source, "--schema", schema, "--k", "2147483648"],
        ["audit", source, "--schema", schema, "--k", 3, "--entropy-l", "NaN"],
        ["audit", source, "--schema", schema, "--k", 3, "--entropy-l", "inf"],
        ["audit", source, "--schema", schema, "--k", 3, "--t-closeness", "1.01"],
        ["audit", source, "--schema", schema, "--k", 3, "--max-suppression", "-1"],
        ["audit", source, "--schema", schema, "--k", 3, "--relaxed"],
        ["anonymize", source, *options],
        ["verify", source, *options],
        ["verify", bad_input, sample, *options],
        ["bogus", source, *options],
    ]:
        run(binary, *args, code=2)


def broken_console_pipes(binary, folder, source, candidate, options):
    def run_with_broken_pipe(args, stream):
        read_end, write_end = os.pipe()
        os.close(read_end)
        streams = {"stdout": subprocess.PIPE, "stderr": subprocess.PIPE}
        streams[stream] = write_end
        try:
            result = subprocess.run(
                [str(binary), *map(str, args)], **streams, text=True,
                encoding="utf-8", timeout=30, restore_signals=True,
            )
        finally:
            os.close(write_end)
        assert result.returncode == 2, (args, stream, result.returncode, result.stderr)
        if stream == "stdout":
            assert "cannot write report to stdout" in result.stderr, result.stderr

    run_with_broken_pipe(("audit", candidate, *options), "stdout")
    run_with_broken_pipe(("verify", source, candidate, *options), "stdout")
    for path in (folder / "broken-new.csv", folder / "broken-existing.csv"):
        previous = b"keep the existing output\n" if path.name == "broken-existing.csv" else None
        if previous is not None:
            path.write_bytes(previous)
        run_with_broken_pipe(("anonymize", source, *options, "--out", path), "stdout")
        assert (path.read_bytes() if path.exists() else None) == previous
        assert not list(folder.glob(".kanon-*"))

    # Force the rejection diagnostic to stderr, with a usable stdout.
    rejected = folder / "broken-stderr.csv"
    header, rows = read_csv(candidate)
    rows[0][-1] = "changed"
    write_csv(rejected, header, rows)
    run(binary, "verify", source, rejected, *options, code=1)
    run_with_broken_pipe(("verify", source, rejected, *options), "stderr")


def no_sensitive_cli(binary, folder):
    source = folder / "unicode.csv"
    source.write_bytes("编号,年龄,备注\r\n1,20,甲\r\n2,21,乙".encode("utf-8"))
    schema = folder / "unicode-schema.json"
    schema.write_text(json.dumps({"columns": [
        {"name": "编号", "role": "direct_id"},
        {"name": "年龄", "role": "numeric_qid", "decimals": 0},
        {"name": "备注", "role": "ignore"},
    ]}), encoding="utf-8")
    options = arguments(schema, {"--k": 2})
    output = folder / "unicode-output.csv"
    report = json.loads(run(binary, "anonymize", source, *options, "--out", output))
    assert output.read_bytes() == '年龄,备注\n"[20,21]",甲\n"[20,21]",乙\n'.encode("utf-8")
    assert report["ncp"] == 1.0 and report["dm"] == 4
    assert json.loads(run(binary, "verify", source, output, *options)) == report
    audited = json.loads(run(binary, "audit", output, *options))
    assert audited["compliant"] is True and audited["actual_k"] == 2 and audited["dm"] == 4
    for field in ("ncp", "actual_distinct_l", "actual_entropy_l", "actual_t_closeness"):
        assert audited[field] is None, (field, audited)
    # The escaped and literal keys must collide even at the document root.
    duplicate = schema.read_text(encoding="utf-8").replace("{", r'{"col\u0075mns":[],', 1)
    schema.write_text(duplicate, encoding="utf-8")
    run(binary, "audit", output, *options, code=2)
    print("CLI adversarial fixtures: Unicode/CRLF, absent sensitive metrics and duplicate schema keys passed.")


def limit_output_size():
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (8, 8))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=None)
    args = parser.parse_args()
    binary = (args.binary if args.binary is not None else resolve_default_binary()).resolve()
    if not binary.is_file():
        parser.error("build the Native executable with moon build --target native --release, or pass --binary")
    with tempfile.TemporaryDirectory(prefix="kanon-oracle-") as temp:
        folder = Path(temp)
        examples_and_errors(binary, folder)
        compare_large_tables(binary, folder)


if __name__ == "__main__":
    main()
