#!/usr/bin/env python3
"""Exploratory, not preregistered: what the tests dropped by the examiner's re-verification would have found.

python3 dropped_tests.py --candidate <checkout with a built pilot> --copies <out>/examiner-tests <out>/<variant> [...]

A test is dropped when the value the examiner wrote differs from the value it derives independently. Each dropped test is run
with both values, on the reference and on the code the examiner saw. `right`: passes on the reference. `finds`: right, and
fails on that code. Prints one JSON line per dropped test (a test dropped in several cycles is counted once)."""
import argparse, json, re
from pathlib import Path
from run_pairs import excluded
from collect_metrics import Run, check


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--candidate", required=True, type=Path); ap.add_argument("--copies", required=True, type=Path)
    ap.add_argument("outs", nargs="+", type=Path)
    a = ap.parse_args()
    for out in a.outs:
        for row in map(json.loads, (out / "results.jsonl").read_text().splitlines()):
            if excluded(row): continue
            run = Run(row, a.copies)
            confirmed = run.record.get("examinerExaminations") or []
            seen = run.before_repair(1) if confirmed else run.final
            module = next(iter(run.task["reference"])).split("/")[1]
            events = {}
            for f in sorted(run.output.rglob("examiner-reverification-disagreement-*.json")):
                event = json.loads(f.read_text())
                if event["finalOutcome"].startswith("dropped"): events[event["testName"]] = event
            for name, event in events.items():
                result = {"variant": out.name, "id": row["id"], "test": name, "expression": event["expression"], "holdout": row.get("holdout")}
                for label in ("written", "derivationASecondTry"):
                    body = event["maskedTestBody"].replace("<hidden>", event[label])
                    files = {**run.task["initialFiles"], f"Tests/{module}Tests/ExaminerScenarioTests.swift":
                             f"import Testing\n@testable import {module}\n\n{body}\n"}
                    files = {p: re.sub(r"\b(file)?private ", "", c) if p.startswith("Tests/") else c for p, c in files.items()}
                    on = {k: check(a.candidate.resolve(), {**files, **s}) for k, s in (("reference", run.task["reference"]), ("seen", seen))}
                    right = name in on["reference"]["passed"]
                    result["written" if label == "written" else "derived"] = {
                        "value": event[label], "ran": on["reference"]["build"], "right": right, "finds": right and name in on["seen"]["failed"]}
                print(json.dumps(result, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
