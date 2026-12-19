#!/usr/bin/env python3
"""Offline repair-regression audit for BatchExaminerStage+Repair.swift's applied fixes.

The production harness must never read a task's held-out holdout tests itself (that boundary
is what keeps "tests pass" from secretly meaning "the examiner peeked at the answer"). So
when a repair is applied and kept, `repair()` only writes the file state from just before
that round (`examiner-repair-prerepair<suffix>.json`) to evidence — never checks it against
holdout itself. This script does that check OFFLINE, for measurement only: it rebuilds both
the pre-repair and the final (post-repair) package with the task's own holdout tests added,
and classifies what the repair actually did:

  fixed_real_defect   - pre-repair FAILED holdout, post-repair PASSES it (the good case)
  regression          - pre-repair PASSED holdout, post-repair FAILS it (repair made it worse)
  unnecessary_but_ok  - both PASS (repair was not needed, but harmless)
  ineffective         - both FAIL (repair didn't fix what holdout actually covers)

Usage:
  python3 audit_repair_regression.py --task <path/to/s-NNN.json> \\
      --pre-repair <examiner-repair-prerepairN.json> --post-repair <dir-with-final-Sources>
      [--build-timeout 120]

`--post-repair` is the run's `root` directory (kept on disk after SuiteTaskRunner removes
only its `.harness-execution` build scratch) — the final Sources/ tree is read from there.
Prints one JSON line with the classification.
"""
import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def write_files(base: Path, files: dict):
    for rel, content in files.items():
        path = base / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)


def build_and_test(package_dir: Path, timeout: int):
    try:
        proc = subprocess.run(["swift", "test", "--build-system", "native"],
                               cwd=package_dir, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return "TIMEOUT", ""
    return ("PASS" if proc.returncode == 0 else "FAIL"), (proc.stdout + proc.stderr)[-2000:]


def classify(pre: str, post: str) -> str:
    if pre == "FAIL" and post == "PASS":
        return "fixed_real_defect"
    if pre == "PASS" and post == "FAIL":
        return "regression"
    if pre == "PASS" and post == "PASS":
        return "unnecessary_but_ok"
    if pre == "FAIL" and post == "FAIL":
        return "ineffective"
    return f"inconclusive(pre={pre},post={post})"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--task", required=True, type=Path)
    ap.add_argument("--pre-repair", required=True, type=Path, help="examiner-repair-prerepair*.json evidence file")
    ap.add_argument("--post-repair", required=True, type=Path, help="run root dir with final Sources/ tree")
    ap.add_argument("--build-timeout", type=int, default=120)
    args = ap.parse_args()
    for p in (args.task, args.pre_repair, args.post_repair):
        if not p.exists():
            sys.exit(f"not found: {p}")

    task = json.loads(args.task.read_text())
    pre_repair_files = json.loads(args.pre_repair.read_text())
    holdout = task.get("holdoutTests", {})

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        pre_dir, post_dir = tmp_path / "pre", tmp_path / "post"
        shutil.copytree(args.post_repair, post_dir, ignore=shutil.ignore_patterns(".harness-execution", ".build"))
        shutil.copytree(args.post_repair, pre_dir, ignore=shutil.ignore_patterns(".harness-execution", ".build"))
        write_files(pre_dir, pre_repair_files)
        write_files(pre_dir, holdout)
        write_files(post_dir, holdout)

        pre_result, pre_log = build_and_test(pre_dir, args.build_timeout)
        post_result, post_log = build_and_test(post_dir, args.build_timeout)

    result = {"task": str(args.task), "pre_repair_holdout": pre_result, "post_repair_holdout": post_result,
              "classification": classify(pre_result, post_result)}
    print(json.dumps(result, ensure_ascii=False))
    if "--verbose" in sys.argv:
        print("--- pre-repair build/test log tail ---\n" + pre_log, file=sys.stderr)
        print("--- post-repair build/test log tail ---\n" + post_log, file=sys.stderr)


if __name__ == "__main__":
    main()
