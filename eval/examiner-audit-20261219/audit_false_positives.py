#!/usr/bin/env python3
"""Offline false-positive audit for BatchExaminerStage's reverifyExpectations drops.

reverifyExpectations drops an examiner test when two independent model derivations
disagree with the literal the examiner itself wrote. The harness never sees the task's
reference implementation when deciding this, by design (the examiner must not read
held-out eval files in production). This script closes that loop OFFLINE, for measurement
only: given the task's own `reference` field (ground truth, never shown to the examiner)
and the evidence files `reverifyExpectations` keeps for every drop
(`examiner-reverified-dropped-<name>.swift`), it re-executes each dropped #expect's left-hand
expression against the reference implementation and classifies the drop:

  correct_drop    - the written literal differs from the reference's actual value
                     (reverification was right to distrust it)
  false_positive   - the written literal MATCHES the reference's actual value
                     (reverification wrongly discarded a correct expectation)
  inconclusive     - the synthesized script did not build/run cleanly

Usage:
  python3 audit_false_positives.py --task <path/to/s-NNN.json> --evidence <run-output-dir>
      [--swift-timeout 30] [--keep-scripts]

Prints one JSON line per dropped assertion, then one summary JSON line with the
false_positive_rate (false_positives / (total - inconclusive)).
"""
import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

EXPECT_RE = re.compile(r"#expect\((?:try )?(.+?) == (.+?)\)\s*$", re.M)


def normalized(text: str) -> str:
    """Port of BatchExaminerStage+Tests.swift's `normalized`: same value, same text modulo
    raw-string quoting, digit-group underscores, a trailing stray `}`/`)`, and ALL whitespace
    EXCEPT inside string literals (2026-12-19 s-171: stripping string-internal spaces made two
    values that differed only in space placement compare equal)."""
    value = text.strip()
    while value.endswith("}"):
        value = value[:-1].strip()
    while (value.startswith("(") and value.endswith(")")
           and value.count("(") == value.count(")")):
        value = value[1:-1].strip()
    if value.count(")") > value.count("(") and value.endswith(")"):
        value = value[:-1]
    value = re.sub(r"(?<=\d)_(?=\d)", "", value)
    value = value.replace('#"', '"').replace('"#', '"')
    out, in_string, escaped = [], False, False
    for ch in value:
        if in_string:
            out.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
        elif ch == '"':
            in_string = True
            out.append(ch)
        elif not ch.isspace():
            out.append(ch)
    return "".join(out)


def transform_all_expects(body: str):
    """Every `#expect(expr == literal)` line becomes a printed, indexed VALUE/THREW line (no
    `Testing` import needed); any other `#expect(...)` shape (property/invariant/throws — no
    written literal to audit) is commented out. Returns (transformed_body, [(expr, written)])."""
    out, targets = [], []
    for line in body.split("\n"):
        m = EXPECT_RE.search(line)
        if m:
            idx = len(targets)
            indent = line[: len(line) - len(line.lstrip())]
            out.append(
                f'{indent}do {{ print("VALUE[{idx}]: " + String(describing: try ({m.group(1)}))) }} '
                f'catch {{ print("THREW[{idx}]: \\(error)") }}'
            )
            targets.append((m.group(1).strip(), m.group(2).strip()))
        elif "#expect" in line:
            out.append("// " + line)
        else:
            out.append(line)
    return "\n".join(out), targets


def build_script(reference_sources: str, body: str):
    transformed, targets = transform_all_expects(body)
    no_attr = re.sub(r"@Test(\([^)]*\))?\s*", "", transformed)
    match = re.search(r"func (\w+)\(", no_attr)
    if not match:
        return None, targets
    name = match.group(1)
    script = f"import Foundation\n{reference_sources}\n{no_attr}\ntry? {name}()\n"
    return script, targets


def execute(script: str, timeout: int, keep: bool):
    with tempfile.NamedTemporaryFile(suffix=".swift", mode="w", delete=False) as fh:
        fh.write(script)
        path = fh.name
    try:
        proc = subprocess.run(["swift", path], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return None, "timeout", path if keep else _unlink(path)
    result = proc.stdout if proc.returncode == 0 else None
    reason = "" if proc.returncode == 0 else proc.stderr.strip()[-500:]
    kept_path = path if keep else _unlink(path)
    return result, reason, kept_path


def _unlink(path: str):
    try:
        Path(path).unlink()
    except OSError:
        pass
    return None


def reference_sources(task: dict) -> str:
    reference = task.get("reference", {})
    return "\n".join(content for path, content in sorted(reference.items()) if path.endswith(".swift"))


def audit(task_path: Path, evidence_dir: Path, timeout: int, keep: bool):
    task = json.loads(task_path.read_text())
    ref_src = reference_sources(task)
    results = []
    for evidence_file in sorted(evidence_dir.glob("examiner-reverified-dropped-*.swift")):
        name = evidence_file.stem.replace("examiner-reverified-dropped-", "")
        body = evidence_file.read_text()
        script, targets = build_script(ref_src, body)
        if script is None:
            results.append({"test": name, "classification": "inconclusive(no_function_found)"})
            continue
        output, reason, kept_path = execute(script, timeout, keep)
        for idx, (expr, written) in enumerate(targets):
            entry = {"test": name, "expression": expr, "written": written}
            if kept_path:
                entry["script"] = kept_path
            if output is None:
                entry["classification"] = f"inconclusive({reason or 'timeout'})"
                results.append(entry)
                continue
            value_lines = [l for l in output.splitlines() if l.startswith(f"VALUE[{idx}]:") or l.startswith(f"THREW[{idx}]:")]
            if not value_lines:
                entry["classification"] = "inconclusive(no_output_for_index)"
                results.append(entry)
                continue
            tag, _, value = value_lines[-1].partition(":")
            value = value.strip()
            entry["reference_value"] = value
            entry["referenceThrew"] = tag.startswith("THREW")
            entry["classification"] = "false_positive" if normalized(value) == normalized(written) else "correct_drop"
            results.append(entry)
    return results


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--task", required=True, type=Path)
    ap.add_argument("--evidence", required=True, type=Path)
    ap.add_argument("--swift-timeout", type=int, default=30)
    ap.add_argument("--keep-scripts", action="store_true")
    args = ap.parse_args()
    if not args.task.exists():
        sys.exit(f"task file not found: {args.task}")
    if not args.evidence.exists():
        sys.exit(f"evidence dir not found: {args.evidence}")
    results = audit(args.task, args.evidence, args.swift_timeout, args.keep_scripts)
    for r in results:
        print(json.dumps(r, ensure_ascii=False))
    total = len(results)
    false_positives = sum(1 for r in results if r["classification"] == "false_positive")
    inconclusive = sum(1 for r in results if r["classification"].startswith("inconclusive"))
    denom = total - inconclusive
    rate = false_positives / denom if denom else None
    print(json.dumps({"summary": True, "task": str(args.task), "total": total,
                       "false_positives": false_positives, "inconclusive": inconclusive,
                       "false_positive_rate": rate}, ensure_ascii=False))


if __name__ == "__main__":
    main()
