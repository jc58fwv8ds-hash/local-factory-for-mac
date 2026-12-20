#!/usr/bin/env python3
"""Copies only the meaningful audit files out of a fixed-HEAD regression's work/ output before
the raw directories are deleted (standing protocol: evidence must reach a durable location
before cleanup, batch15-regression-log/README.md; session precedent: 2026-12-20 session2 kept
outcome.json/examiner-tests.swift/examiner-output.txt/disagreement+dropped evidence and discarded
IsolatedPackageExecution's raw session bookkeeping). Discards kernel/ (internal journal),
isolation/ (per-test crash-isolation bookkeeping, by far the largest and least useful directory),
model-calls.jsonl (raw transcripts), runner.lock, task-started.

Usage: python3 curate_evidence.py <out-dir> <destination-dir>
"""
import shutil
import sys
from pathlib import Path

KEEP_TOP_LEVEL = {"result.json", "kpi.json", "acceptance-contract.json"}
KEEP_ATTEMPT_PREFIXES = ("examiner-output.txt", "examiner-tests.swift",
                         "examiner-reverification-disagreement-", "examiner-reverified-dropped-",
                         "examiner-reverified-0")
# holdout/ is NOT copied whole (2026-12-20 correction): despite the name, it holds per-attempt
# session-*/ subdirectories with the same internal bookkeeping (supervisor.lock, child.json,
# request.json, state.json) kernel/ and isolation/ are excluded for -- only its own top-level
# build-*.json/test-*.json result files are kept.
KEEP_HOLDOUT_TOP_LEVEL_ONLY = True


def curate_one(run_dir: Path, dest: Path):
    dest.mkdir(parents=True, exist_ok=True)
    for name in KEEP_TOP_LEVEL:
        src = run_dir / name
        if src.exists():
            shutil.copy2(src, dest / name)
    holdout = run_dir / "holdout"
    if KEEP_HOLDOUT_TOP_LEVEL_ONLY and holdout.is_dir():
        for f in holdout.iterdir():
            if f.is_file():
                out_sub = dest / "holdout"
                out_sub.mkdir(exist_ok=True)
                shutil.copy2(f, out_sub / f.name)
    for attempt_dir in sorted(run_dir.glob("attempt-*")):
        for f in attempt_dir.iterdir():
            if f.is_file() and f.name.startswith(KEEP_ATTEMPT_PREFIXES):
                out_sub = dest / attempt_dir.name
                out_sub.mkdir(exist_ok=True)
                shutil.copy2(f, out_sub / f.name)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    out, dest = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
    for run_dir in sorted((out / "runs").glob("*-*")):
        task_id = run_dir.name.split("-2026-")[0]
        curate_one(run_dir, dest / task_id)
        print(f"curated {run_dir.name} -> {dest / task_id}")
    results = out / "results.jsonl"
    if results.exists():
        shutil.copy2(results, dest / "results.jsonl")
        print(f"copied {results} -> {dest / 'results.jsonl'}")


if __name__ == "__main__":
    main()
