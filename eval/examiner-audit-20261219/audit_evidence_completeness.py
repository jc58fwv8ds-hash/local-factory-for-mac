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

Level 2 (chappy review 2026-12-20 10:16 (3): existence alone is Level 1 of a five-level scale --
"証跡ファイルの中身が空でも検出できるか / ファイルが別のテストの証跡でも通過しないか / 必須フィー
ルドが欠落していないか / 削除理由と証跡内容が一致しているか"): a file existing is not the same as
it being THIS drop's evidence. For each claimed drop this additionally requires, from the files
that passed Level 1:
  - the dropped-test .swift body is non-empty and actually defines `func <name>(` -- catches an
    empty file and a file that is some OTHER test's body sitting under this test's expected name.
  - at least one same-name disagreement JSON parses, has every field reverifyExpectations always
    writes (testName/written/derivationAFirstTry/derivationASecondTry/finalOutcome/maskedTestBody)
    non-empty, whose testName matches exactly (not just the filename prefix match Level 1 uses),
    whose finalOutcome is the drop outcome (not a kept-after-agreement event that happens to share
    a filename prefix), and whose written/derivationASecondTry agree with the "written X;
    independently derived Y" reason string recorded in examinerCheck -- i.e. the claimed REASON
    for the drop and the evidence's own DERIVATION VALUES must be the same event, not just two
    artifacts that both exist. Reported separately from Level 1 gaps (different failure shape: the
    file is there, but it does not actually back up what was claimed).

Usage: audit_evidence_completeness.py <task-output-dir>  (the dir containing kpi.json)
"""
import json
import re
import sys
from pathlib import Path

DISAGREEMENT_FIELDS = ("testName", "written", "derivationAFirstTry", "derivationASecondTry",
                        "finalOutcome", "maskedTestBody")
REASON_PATTERN = re.compile(r"^written (.*); independently derived (.*)$", re.DOTALL)


def level2_check(task_dir: Path, label: str, name: str, reason: str) -> list:
    """Returns a list of human-readable problems; empty means this drop's evidence is usable, not
    just present."""
    problems = []
    matches = list(task_dir.rglob(f"examiner-reverified-dropped-{name}.swift"))
    for path in matches:
        text = path.read_text(encoding="utf-8", errors="replace")
        if not text.strip():
            problems.append(f"{label}/{name}: {path.name} exists but is empty")
        elif f"func {name}(" not in text:
            problems.append(f"{label}/{name}: {path.name} exists but does not define `func {name}(` "
                             f"-- looks like a different test's body")

    reason_match = REASON_PATTERN.match(reason or "")
    claimed_written = reason_match.group(1) if reason_match else None
    claimed_derived = reason_match.group(2) if reason_match else None
    if reason_match is None:
        problems.append(f"{label}/{name}: drop reason does not match the known "
                         f"\"written X; independently derived Y\" shape: {reason!r}")

    candidates = list(task_dir.rglob(f"examiner-reverification-disagreement-{name}-*.json"))
    matched_event = False
    event_problems = []
    for path in candidates:
        try:
            event = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as error:
            event_problems.append(f"{path.name}: invalid JSON ({error})")
            continue
        missing = [f for f in DISAGREEMENT_FIELDS if not str(event.get(f, "")).strip()]
        if missing:
            event_problems.append(f"{path.name}: missing/empty field(s) {missing}")
            continue
        if event["testName"] != name:
            event_problems.append(f"{path.name}: testName {event['testName']!r} != claimed drop name {name!r}")
            continue
        if event["finalOutcome"] != "droppedAfterSecondOpinionAlsoDisagreed":
            event_problems.append(f"{path.name}: finalOutcome {event['finalOutcome']!r} is not a drop outcome")
            continue
        if claimed_written is not None:
            derived_for_compare = "unclear" if event["derivationASecondTry"] == "" else event["derivationASecondTry"]
            if event["written"] != claimed_written or derived_for_compare != claimed_derived:
                event_problems.append(f"{path.name}: written/derivationASecondTry "
                                       f"({event['written']!r}/{event['derivationASecondTry']!r}) do not match "
                                       f"the drop reason ({claimed_written!r}/{claimed_derived!r})")
                continue
        matched_event = True
        break
    if not matched_event and candidates:
        problems.append(f"{label}/{name}: {len(candidates)} same-name disagreement JSON file(s) found, "
                         f"none actually back up this drop: " + "; ".join(event_problems))
    return problems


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
    total_claimed, total_missing, total_level2 = 0, [], []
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
            else:
                total_level2.extend(level2_check(task_dir, label, name, reason))

    if total_missing:
        print(f"INCOMPLETE: {task_dir}: {len(total_missing)}/{total_claimed} claimed drops have "
              f"NO evidence file on disk -- this run cannot be audited for false positives on "
              f"these names, same failure shape as s-166 (2026-12-19/20):")
        for label, name, reason in total_missing:
            print(f"  - {label}/{name}: {reason}")
        return 1
    if total_level2:
        print(f"LEVEL2 INCONSISTENT: {task_dir}: {len(total_level2)} claimed drop(s) have evidence "
              f"FILES present but the content does not actually back up the claim (empty body, "
              f"wrong test's body, missing/invalid disagreement fields, or a disagreement event "
              f"that does not match the drop reason):")
        for problem in total_level2:
            print(f"  - {problem}")
        return 3
    print(f"OK: {task_dir}: {total_claimed} claimed drop(s), all have evidence files on disk "
          f"AND the content backs up what was claimed (level 1+2)")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(audit(Path(sys.argv[1])))
