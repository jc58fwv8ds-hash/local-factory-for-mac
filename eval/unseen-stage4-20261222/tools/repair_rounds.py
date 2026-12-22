#!/usr/bin/env python3
"""Exploratory, not preregistered: the code of every repair round that was not adopted, on the hidden tests and the confirmed tests.

python3 repair_rounds.py --candidate <checkout with a built pilot> --copies <out>/examiner-tests <out>/<variant> [...]

Prints one JSON line per state: the code before the repair, after each round, and the reference. A confirmed test that fails on the
reference has a wrong expectation."""
import argparse, json, re
from pathlib import Path
from collect_metrics import Run, check, only_tests


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--candidate", required=True, type=Path); ap.add_argument("--copies", required=True, type=Path)
    ap.add_argument("outs", nargs="+", type=Path)
    a = ap.parse_args()
    for out in a.outs:
        for row in map(json.loads, (out / "results.jsonl").read_text().splitlines()):
            run = Run(row, a.copies)
            exams = {e["cycle"]: e for e in run.record.get("examinerExaminations") or []}
            for c in run.record.get("examinerCycles") or []:
                if c["outcome"].startswith(("applied", "partiallyApplied")): continue
                before, names = run.before_repair(c["cycle"]), exams[c["cycle"]]["confirmed"]
                suffix = "" if c["cycle"] == 1 else f"-c{c['cycle']}"
                states = {"before": before}
                for number in (r["round"] for r in c["repairRounds"]):
                    f = run.evidence("examiner-repair-diff" + suffix + ("" if number == 1 else f"-{number}") + ".json")
                    if f: states[f"round{number}"] = {**before, **{e["path"]: e["proposedContent"] for e in json.loads(f.read_text())}}
                states["reference"] = run.task["reference"]
                target = run.task["protectedTests"][0].rsplit("/", 1)[0]
                tests = {f"{target}/ExaminerScenarioTests.swift": only_tests(run.examiner_tests(c["cycle"], len(exams)), names)}
                opened = {p: re.sub(r"\b(file)?private ", "", t) if p.startswith("Tests/") else t for p, t in run.task["initialFiles"].items()}
                for state, code in states.items():
                    hidden = check(a.candidate.resolve(), {**run.task["initialFiles"], **code, **run.task["holdoutTests"]})
                    confirmed = check(a.candidate.resolve(), {**opened, **code, **tests})
                    print(json.dumps({"out": "/".join(out.parts[-2:]), "id": row["id"], "cycle": c["cycle"], "state": state,
                                      "hiddenOK": hidden["ok"], "hiddenFailed": sorted(hidden["failed"]), "build": hidden["build"],
                                      "examinerPassed": sorted(confirmed["passed"] & set(names)),
                                      "examinerFailed": sorted(confirmed["failed"] & set(names))}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
