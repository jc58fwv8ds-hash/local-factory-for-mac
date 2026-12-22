#!/usr/bin/env python3
"""Exploratory, not preregistered: examiner tests that passed before a repair round and failed in the harness's own recheck after it.

python3 lost_tests.py --candidate <checkout with a built pilot> --copies <out>/examiner-tests <out>/<variant> [...]

The recheck runs the whole examiner file, but a repair is adopted when the confirmed tests pass. Prints one JSON line per recheck; `lost`
gives each test that went from pass to fail, with whether its expected value is right (it passes on the reference)."""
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
            cycles = run.record.get("examinerCycles") or []
            if not cycles: continue
            executions = []
            for f in run.output.rglob("test-*.json"):
                output = "" if f.name.endswith("adjudicated.json") else json.loads(f.read_text()).get("output", "")
                if "examiner_" in output: executions.append((f.stat().st_mtime, f.parent.name, output))
            target, state = run.task["protectedTests"][0].rsplit("/", 1)[0], {}
            opened = {p: re.sub(r"\b(file)?private ", "", c) if p.startswith("Tests/") else c for p, c in run.task["initialFiles"].items()}
            for _, name, output in sorted(executions):
                now = {**{t: "pass" for t in re.findall(r"✔ Test (examiner_\w+)\(\) passed", output)},
                       **{t: "fail" for t in re.findall(r"✘ Test (examiner_\w+)\(\) (?:failed|recorded)", output)}}
                recheck = re.fullmatch(r"examiner-recheck(?:-c(\d+))?(?:-(\d+))?", name)
                if recheck:
                    cycle, number = int(recheck[1] or 1), int(recheck[2] or 1)
                    record = next(c for c in cycles if c["cycle"] == cycle)
                    lost = sorted(t for t in now if now[t] == "fail" and state.get(t) == "pass")
                    right = set()
                    if lost:
                        tests = {f"{target}/ExaminerScenarioTests.swift": only_tests(run.examiner_tests(cycle, len(cycles)), lost)}
                        right = check(a.candidate.resolve(), {**opened, **run.task["reference"], **tests})["passed"]
                    adopted = record["outcome"].startswith(("applied", "partiallyApplied")) and number == record["repairRounds"][-1]["round"]
                    print(json.dumps({"out": "/".join(out.parts[-2:]), "id": row["id"], "cycle": cycle, "round": number, "adopted": adopted,
                                      "ran": len(now), "lost": {t: t in right for t in lost}}, ensure_ascii=False), flush=True)
                state.update(now)


if __name__ == "__main__":
    main()
