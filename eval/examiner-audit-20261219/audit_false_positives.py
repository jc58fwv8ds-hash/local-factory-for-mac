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


def balanced_paren_contents(text: str, start: int):
    """From just after a call's opening '(' (index `start`), the text up to its matching ')'
    and the index past it — tracking ()/[]/{} depth and skipping string-literal contents
    (escapes included), so a nested call, collection literal or string cannot end the scan
    early. None if unbalanced. Port of BatchExaminerStage+Tests.swift's balancedParenContents."""
    depth, i, in_string, escaped = 1, start, False, False
    while i < len(text):
        ch = text[i]
        if in_string:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
        else:
            if ch == '"':
                in_string = True
            elif ch in "([{":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    return text[start:i], i + 1
            elif ch in "]}":
                depth -= 1
        i += 1
    return None


def has_top_level_comma(text: str) -> bool:
    depth, in_string, escaped = 0, False, False
    for ch in text:
        if in_string:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            continue
        if ch == '"':
            in_string = True
        elif ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            return True
    return False


def split_bare_equality(args_raw: str):
    """The top-level ' == ' split of a #expect(...) call's argument text — a bare `a == b`,
    never `boolExpr, "message"` (2026-12-19 batch15 regression, s-167 live: a line-anchored
    regex misread an invariant's `cond ? result == a : result <= b` ternary, nested inside a
    #expect(..., "message") call, as if it were a bare equality, and would have dropped a
    valid invariant test as an unrelated side effect). None when there is no such split."""
    args = args_raw.strip()
    if args.startswith("try "):
        args = args[4:]
    if has_top_level_comma(args):
        return None
    depth, in_string, escaped = 0, False, False
    i = 0
    while i < len(args):
        ch = args[i]
        if in_string:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
        elif ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "=" and depth == 0 and i + 1 < len(args) and args[i + 1] == "=" \
                and i > 0 and args[i - 1] == " " and i + 2 < len(args) and args[i + 2] == " ":
            return args[:i - 1].strip(), args[i + 2:].strip()
        i += 1
    return None


def expectation_calls(body: str):
    """Every `#expect(...)` call's (open_at, args, end) in order, by a single balanced-paren
    scan — open_at is the index of '#', end is just past the matching ')'."""
    calls, search_start = [], 0
    while True:
        open_at = body.find("#expect(", search_start)
        if open_at == -1:
            break
        result = balanced_paren_contents(body, open_at + len("#expect("))
        if result is None:
            break
        args, end = result
        calls.append((open_at, args, end))
        search_start = end
    return calls


def expectation_literals(body: str):
    """Every bare `== <literal>` assertion in the body, in order — see split_bare_equality."""
    targets = []
    for _, args, _ in expectation_calls(body):
        pair = split_bare_equality(args)
        if pair:
            targets.append(pair)
    return targets


def transform_all_expects(body: str):
    """Every bare-equality #expect call becomes a printed, indexed VALUE/THREW statement (no
    `Testing` import needed); every other #expect call (property/invariant/throws — no written
    literal to audit, including one with a nested `==` inside a non-equality expression, e.g. a
    ternary in an invariant's boolean argument) is replaced with a no-op, by exact character
    offset rather than line-counting (so a call spanning several lines cannot misalign the two).
    Returns (transformed_body, [(expr, written)])."""
    targets, pieces, cursor = [], [], 0
    for open_at, args, end in expectation_calls(body):
        pieces.append(body[cursor:open_at])
        pair = split_bare_equality(args)
        if pair:
            idx = len(targets)
            targets.append(pair)
            # #expect(...) is always a standalone statement in Swift Testing usage (never a
            # sub-expression), so the whole call text is replaced with a statement, not another
            # expression — wrapping it as `{ ... }()` hit "cannot call value of non-function
            # type '()'" (closure type inference needs more context than a bare statement gives it).
            pieces.append(f'do {{ print("VALUE[{idx}]: " + String(describing: try ({pair[0]}))) }} '
                           f'catch {{ print("THREW[{idx}]: \\(error)") }}')
        else:
            pieces.append('_ = ()')  # no-op statement
        cursor = end
    pieces.append(body[cursor:])
    return "".join(pieces), targets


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
    # rglob, not glob (2026-12-20 fixed-HEAD regression): evidence lives under attempt-N/ (and,
    # across examiner re-examination cycles, deeper still), never directly in the run's top-level
    # output dir. A non-recursive glob here silently prints "0 drops, null rate" for a run that
    # actually has drops -- exactly the s-166-shaped "unauditable" gap chappy's review warned
    # about, except this time the evidence was never missing, the audit just never looked.
    for evidence_file in sorted(evidence_dir.rglob("examiner-reverified-dropped-*.swift")):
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
