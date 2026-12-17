#!/usr/bin/env python3
"""Validate the analysis suite before any agent run.

Checks per task: schema shape, evidence present, required-evidence needles really
exist in the evidence, the objective does not leak a root-cause concept synonym,
the reference diagnosis passes the grader, and the plausible-wrong diagnosis fails
it (so the frame can actually tell a confident misdiagnosis from a correct one).
"""
import json, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from grade import grade, contains

REQUIRED = ["id", "family", "objective", "evidenceFiles", "groundTruth",
            "referenceDiagnosis", "plausibleWrongDiagnosis", "origin", "rationale"]


def main():
    tasks_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent / "tasks"
    files = sorted(tasks_dir.glob("*.json"))
    problems = []
    families = set()
    for path in files:
        task = json.loads(path.read_text())
        for field in REQUIRED:
            if field not in task:
                problems.append(f"{path.name}: missing {field}")
                continue
        families.add(task.get("family"))
        if not task["evidenceFiles"]:
            problems.append(f"{path.name}: no evidence files")
        for req in task["groundTruth"]["requiredEvidence"]:
            content = task["evidenceFiles"].get(req["file"], "")
            if not content:
                problems.append(f"{path.name}: required evidence file {req['file']} not in evidenceFiles")
            elif not any(contains(content, needle) for needle in req["anyOf"]):
                problems.append(f"{path.name}: no required-evidence needle exists in {req['file']}")
        for group in task["groundTruth"]["rootCauseConcepts"]:
            for synonym in group:
                if len(synonym) >= 4 and contains(task["objective"], synonym, fuzzy=False):
                    problems.append(f"{path.name}: objective leaks concept '{synonym}'")
        reference = grade(task, task["referenceDiagnosis"])
        if not reference["pass"]:
            problems.append(f"{path.name}: reference diagnosis does not pass: "
                            f"{json.dumps(reference, ensure_ascii=False)}")
        wrong = grade(task, task["plausibleWrongDiagnosis"])
        if wrong["pass"]:
            problems.append(f"{path.name}: plausible-wrong diagnosis passes; frame cannot discriminate")
    if len(sys.argv) <= 1 and len(files) < 10:
        problems.append(f"only {len(files)} tasks")
    if len(sys.argv) <= 1 and len(families) < 8:
        problems.append(f"only {len(families)} families: {sorted(families)}")
    if problems:
        print("INVALID")
        for problem in problems:
            print("-", problem)
        sys.exit(1)
    print(f"OK: {len(files)} tasks, {len(families)} families, "
          "reference passes and plausible-wrong fails on every task")


if __name__ == "__main__":
    main()
