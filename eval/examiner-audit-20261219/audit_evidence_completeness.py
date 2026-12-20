#!/usr/bin/env python3
"""Evidence-completeness guard (chappy review 2026-12-20 07:32 (a)3 / (e): "s-166's 7 drops are
unauditable" must never happen silently again). For one task's output directory (the directory
SuiteTaskRunner writes kpi.json/result.json into), checks that every reverifyExpectations drop
the run CLAIMS (via examinerCheck's "reverified" dict, read from result.json, and from any
examinerExaminations snapshot the repair stage took before overwriting examinerCheck) has a
matching evidence file on disk -- the dropped test's full source
(examiner-reverified-dropped-<name>.swift) and, since 2026-12-20 commit 648411f, the structured
disagreement event (examiner-reverification-disagreement-*.json) for the A1/A2 derivation that
produced the drop. Exits non-zero and prints exactly which names are missing evidence (never
"whatever was found" without saying what wasn't), so a batch run can be evaluated as
complete/incomplete on this axis before anyone writes a report number from it.

Usage: audit_evidence_completeness.py <task-output-dir>  (the dir containing kpi.json)
"""
import json
import sys
from pathlib import Path


def find_examiner_checks(result: dict) -> list:
    """Every examinerCheck-shaped dict reachable in this run's result.json: the live one (absent
    if repair() ran and overwrote it) and any examinerExaminations snapshot taken before repair
    overwrote it (BatchExaminerStage+Repair.swift narrows examinerCheck to outcome/confirmed/
    verdicts/examples/repairRounds, silently dropping the richer "reverified" field -- this is
    exactly the gap the snapshot array exists to cover, per project_s171_examiner_expectation_fix
    memory)."""
    checks = []
    if isinstance(result.get("examinerCheck"), dict):
        checks.append(("examinerCheck", result["examinerCheck"]))
    for i, snap in enumerate(result.get("examinerExaminations", []) or []):
        if isinstance(snap, dict):
            checks.append((f"examinerExaminations[{i}]", snap))
    return checks


def audit(task_dir: Path) -> int:
    result_path = task_dir / "result.json"
    if not result_path.exists():
        print(f"INCOMPLETE: {task_dir}: no result.json (run never reached a state with examinerCheck "
              f"at all -- this is not the same as 'no drops', say so explicitly)")
        return 2
    result = json.loads(result_path.read_text())
    checks = find_examiner_checks(result)
    if not checks:
        print(f"OK: {task_dir}: no examinerCheck recorded (examiner did not run this cycle) -- "
              f"nothing to audit, not the same as 'audited and clean'")
        return 0

    # rglob, not glob: evidence lives under attempt-N/ (and deeper, across re-examination
    # cycles), never directly in the run's top-level output dir (2026-12-20: the same mistake
    # audit_false_positives.py had, fixed there after it silently printed "0 drops" for a run
    # that actually had drops).
    all_evidence_files = {p.name for p in task_dir.rglob("*")}
    total_claimed, total_missing = 0, []
    for label, check in checks:
        reverified = check.get("reverified") or {}
        if not isinstance(reverified, dict):
            continue
        for name, reason in reverified.items():
            total_claimed += 1
            dropped_swift = f"examiner-reverified-dropped-{name}.swift"
            has_body = dropped_swift in all_evidence_files
            disagreement_events = [f for f in all_evidence_files
                                    if f.startswith(f"examiner-reverification-disagreement-{name}-")]
            if not has_body:
                total_missing.append((label, name, "missing dropped-test body file: " + dropped_swift))
            # Disagreement events are only expected from runs built after commit 648411f
            # (2026-12-20); older binaries never wrote them. Report absence as informational,
            # not a failure, so pre-fix runs aren't wrongly marked incomplete by a capability
            # that did not exist yet.
            if not disagreement_events:
                print(f"NOTE: {task_dir}: {label}/{name}: no disagreement-event JSON found "
                      f"(expected only from binaries built at/after 648411f)")

    if total_missing:
        print(f"INCOMPLETE: {task_dir}: {len(total_missing)}/{total_claimed} claimed drops have "
              f"NO evidence file on disk -- this run cannot be audited for false positives on "
              f"these names, same failure shape as s-166 (2026-12-19/20):")
        for label, name, reason in total_missing:
            print(f"  - {label}/{name}: {reason}")
        return 1
    print(f"OK: {task_dir}: {total_claimed} claimed drop(s), all have evidence files on disk")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(audit(Path(sys.argv[1])))
