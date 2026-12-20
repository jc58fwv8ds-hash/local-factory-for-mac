#!/usr/bin/env python3
"""Generates every count for the fixed-HEAD batch15 regression (chappy review 2026-12-20 11:26
(d), P0-1..P0-4 / 01:07 (d)1 "集計値は手作業で記載するのではなく、監査ログから自動生成して
ください") directly from the live run's own results.jsonl and each task's result.json/examiner
evidence -- nothing here is hand-typed. Run this BEFORE deleting any work/ evidence (the
batch15-regression-log README's standing rule: a run's drop evidence and audit results must
reach a durable log before the raw directories are cleaned up).

Usage: python3 aggregate_fixedhead.py <out-dir>   (e.g. work/batch15-regression-20261220-fixedhead-1f5b3fe)
"""
import json
import sys
from pathlib import Path


def examiner_checks(result):
    """Every examinerCheck-shaped dict in one task's result.json (same shape as
    audit_evidence_completeness.py's find_examiner_checks): the live one plus any
    examinerExaminations snapshot taken before repair() overwrote it."""
    checks = []
    if isinstance(result.get("examinerCheck"), dict):
        checks.append(result["examinerCheck"])
    for snap in result.get("examinerExaminations", []) or []:
        if isinstance(snap, dict):
            checks.append(snap)
    return checks


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "work/batch15-regression-20261220-fixedhead-1f5b3fe").resolve()
    results_path = out / "results.jsonl"
    if not results_path.exists():
        sys.exit(f"no results.jsonl at {results_path}")
    rows = [json.loads(l) for l in results_path.read_text().splitlines() if l.strip()]

    conditions = {r.get("provenance", {}).get("conditions") for r in rows}
    print(f"Tasks measured: {len(rows)}")
    print(f"Distinct provenance conditions: {len(conditions)} (must be 1 for a valid fixed-binary regression)")
    if len(conditions) == 1 and rows:
        full = rows[0]["provenance"]["full"]
        print(f"  candidateCommit: {full.get('candidateCommit')}")
        build = full.get("harnessBuild", {})
        print(f"  harnessBuild: sha256={build.get('sha256')} bytes={build.get('bytes')}")
    print()

    holdout_pass = sum(1 for r in rows if r.get("holdout") == "PASS")
    false_success = sum(1 for r in rows if r.get("falseSuccess"))
    print(f"holdout PASS: {holdout_pass}/{len(rows)}")
    print(f"falseSuccess: {false_success}/{len(rows)}")
    print()

    print(f"{'id':10} {'holdout':8} {'falseSuccess':13} {'proxySuccess':13} {'examinerOutcome':20} {'invariantStatuses':40} {'reverifiedDrops'}")
    total_invariant_statuses = {}
    total_reverified_drops = 0
    for r in sorted(rows, key=lambda r: r.get("id", "")):
        tid = r.get("id", "?")
        run_dirs = sorted((out / "runs").glob(f"{tid}-*")) if (out / "runs").exists() else []
        result = {}
        if run_dirs:
            result_path = run_dirs[-1] / "result.json"
            if result_path.exists():
                result = json.loads(result_path.read_text())
        checks = examiner_checks(result)
        outcomes = sorted({c.get("outcome") for c in checks if c.get("outcome")})
        statuses = {}
        for c in checks:
            for status in (c.get("invariants") or {}).values():
                statuses[status] = statuses.get(status, 0) + 1
                total_invariant_statuses[status] = total_invariant_statuses.get(status, 0) + 1
        reverified_drops = sum(len(c.get("reverified") or {}) for c in checks)
        total_reverified_drops += reverified_drops
        print(f"{tid:10} {str(r.get('holdout')):8} {str(r.get('falseSuccess')):13} {str(r.get('proxySuccess')):13} "
              f"{','.join(outcomes) or '-':20} {str(statuses) if statuses else '-':40} {reverified_drops}")

    print()
    print(f"Invariant statuses across all tasks (chappy 11:26 (b) fix, live effect): {total_invariant_statuses or 'none observed'}")
    print(f"Total reverification drops across all tasks: {total_reverified_drops}")
    print()
    print("Note: this regression's numbers are NOT added to the cumulative 150-task success rate "
          "(standing project rule; this is a fixed-HEAD safety regression, not a fresh task measurement).")


if __name__ == "__main__":
    main()
