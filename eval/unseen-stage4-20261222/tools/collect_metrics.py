#!/usr/bin/env python3
"""The eight Stage 4 metrics (PREREGISTRATION.md) for one variant, from the evidence of its runs.

python3 collect_metrics.py --candidate <checkout with a built pilot> --copies <out>/examiner-tests <out>/<variant> [<out>/<variant>-retry1 ...]

Reads result.json, not kpi.json: the baseline binary writes the examiner fields only to result.json. Metrics 1 and 8 are
kpi.py's firstPass and success, computed the same way. Packages are built and tested in the OS sandbox through
`HarnessKernelPilot --suite-check`; nothing here is shown to a model. Prints one JSON line per run, then a summary line."""
import argparse, json, os, re, shutil, subprocess, uuid
from pathlib import Path
from run_pairs import excluded

SUITE = Path(__file__).resolve().parent.parent
EXAMINED = ("confirmed", "examinerPassed", "failuresNotConfirmed")
EDITED = ("applied", "examinerTestsStillFail", "doesNotCompile", "testsFail")


def check(candidate, files):
    """{build, passed, failed, ok} of a package given as {path: text}."""
    work = candidate / "work" / f"b5m-{uuid.uuid4().hex[:12]}"
    evidence = work.with_name(work.name + "-evidence")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("CLAUDE", "AI_AGENT", "CODEX", "GEMINI_CLI", "CURSOR_"))}
    try:
        for path, text in files.items():
            (work / path).parent.mkdir(parents=True, exist_ok=True)
            (work / path).write_text(text, encoding="utf-8")
        p = subprocess.run([str(candidate / ".build/debug/HarnessKernelPilot"), "--suite-check", str(candidate), str(work), str(evidence)],
                           capture_output=True, text=True, timeout=600, env={**env, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"})
        lines = [l for l in p.stdout.splitlines() if l.startswith("{")]
        if not lines: raise RuntimeError((p.stdout + p.stderr)[-800:])
        r = json.loads(lines[-1]); output = r.get("test", {}).get("output", "")
        return {"build": r["build"]["exit"] == 0, "ok": r.get("test", {}).get("exit") == 0,
                "passed": set(re.findall(r"✔ Test (\w+)\(\) passed", output)), "failed": set(re.findall(r"✘ Test (\w+)\(\) failed", output))}
    finally:
        shutil.rmtree(work, ignore_errors=True); shutil.rmtree(evidence, ignore_errors=True)


def only_tests(source, names):
    """The examiner file reduced to the named tests, as the harness isolates them (header + test bodies)."""
    parts = source.split("@Test")
    return parts[0] + "".join("@Test" + p for p in parts[1:] if any(re.search(rf"func {re.escape(n)}\(", p) for n in names))


class Run:
    def __init__(self, row, copies):
        self.row, self.task = row, json.loads((SUITE / "tasks" / f"{row['id']}.json").read_text())
        self.output, self.root = Path(row["output"]), Path(row["root"])
        record = self.output / "result.json"
        self.record = json.loads(record.read_text()) if record.exists() else {}
        self.copies = sorted((copies / self.output.name).glob("*.swift"), key=lambda p: int(p.stem))
        self.final = {str(p.relative_to(self.root)): p.read_text() for p in self.root.glob("Sources/**/*.swift")}

    def evidence(self, name): return next(iter(self.output.rglob(name)), None)

    def before_repair(self, cycle):
        f = self.evidence("examiner-repair-prerepair" + ("" if cycle == 1 else f"-c{cycle}") + ".json")
        return json.loads(f.read_text()) if f else None

    def examiner_tests(self, cycle, cycles):
        if len(self.copies) >= cycle: return self.copies[cycle - 1].read_text()
        f = self.evidence("examiner-tests.swift")
        return f.read_text() if f and cycles == 1 else None


def measure(run, candidate):
    files, holdout = run.task["initialFiles"], run.task["holdoutTests"]
    target = run.task["protectedTests"][0].rsplit("/", 1)[0]
    opened = {p: re.sub(r"\b(file)?private ", "", c) if p.startswith("Tests/") else c for p, c in files.items()}
    results = {}

    def with_holdout(sources):
        key = json.dumps(sources, sort_keys=True)
        if key not in results: results[key] = check(candidate, {**files, **sources, **holdout})
        return results[key]

    last = (run.record.get("examinerCheck") or {}).get("outcome", "")
    confirmed = run.record.get("examinerExaminations") or []
    repairs = run.record.get("examinerCycles") or []
    out = {"id": run.row["id"], "run": run.output.name, "firstPass": run.row.get("modelFirstPass") == "MODEL_FIRST_PASS_PASS",
           "success": bool(run.row.get("proxySuccess")), "falseSuccess": bool(run.row.get("falseSuccess")), "phase": run.row.get("phase"),
           "seconds": run.row.get("seconds"), "recoveryActions": run.row.get("recoveryActions"), "lastExaminerOutcome": last,
           "examined": bool(confirmed) or last in EXAMINED, "fired": bool(confirmed), "findings": [], "repairs": []}
    states = {c["cycle"]: run.before_repair(c["cycle"]) for c in confirmed}
    entering = states.get(1) if confirmed else run.final
    if out["examined"]:
        out["enteringHoldout"] = with_holdout(entering)["ok"] if entering else None

    for exam in confirmed:
        cycle, names, tests = exam["cycle"], exam["confirmed"], run.examiner_tests(exam["cycle"], len(confirmed))
        on = {}
        if tests and states[cycle]:
            exam_file = {f"{target}/ExaminerScenarioTests.swift": only_tests(tests, names)}
            on = {label: check(candidate, {**opened, **sources, **exam_file})
                  for label, sources in (("reference", run.task["reference"]), ("beforeRepair", states[cycle]))}
        for name in names:
            verdict = "inconclusive"
            if on and name in on["reference"]["passed"] and name not in on["beforeRepair"]["passed"]: verdict = "correct"
            elif on and name in on["reference"]["failed"]: verdict = "wrong"
            out["findings"].append({"cycle": cycle, "test": name, "verdict": verdict,
                                    "blind": [b for b in exam.get("blind") or [] if b.get("test") == name]})

    for repair in repairs:
        cycle = repair["cycle"]
        rounds = [r.get("outcome") for r in repair.get("repairRounds") or []]
        adopted = repair["outcome"].startswith(("applied", "partiallyApplied"))
        entry = {"cycle": cycle, "outcome": repair["outcome"], "rounds": rounds, "executed": any(r in EDITED for r in rounds), "adopted": adopted}
        before, after = states.get(cycle), states.get(cycle + 1) or run.final
        if adopted and before:
            b, a = with_holdout(before), with_holdout(after)
            verdicts = [f["verdict"] for f in out["findings"] if f["cycle"] == cycle]
            entry.update(holdoutBefore=b["ok"], holdoutAfter=a["ok"], brokenTests=sorted(b["passed"] - a["passed"]),
                         newlyPassingTests=sorted(a["passed"] - b["passed"]),
                         genuine="correct" in verdicts and a["ok"], regression=bool(b["passed"] - a["passed"]))
        out["repairs"].append(entry)
    out["detected"] = any(f["verdict"] == "correct" for f in out["findings"])
    return out


def rate(n, d): return f"{n}/{d}" + (f" ({100 * n / d:.0f}%)" if d else "")


def summary(runs, excluded):
    examined = [r for r in runs if r["examined"]]
    defective = [r for r in examined if r.get("enteringHoldout") is False]
    findings = [f for r in runs for f in r["findings"]]
    judged = [f for f in findings if f["verdict"] != "inconclusive"]
    repairs = [p for r in runs for p in r["repairs"]]
    executed, adopted = [p for p in repairs if p["executed"]], [p for p in repairs if p["adopted"]]
    return {"summary": True, "validRuns": len(runs), "excludedRows": excluded,
            "1_firstPass": rate(sum(r["firstPass"] for r in runs), len(runs)),
            "examinerRan": rate(len(examined), len(runs)),
            "2_examinerFired": rate(sum(r["fired"] for r in examined), len(examined)),
            "3_defectsDetected": rate(sum(r["detected"] for r in defective), len(defective)),
            "3_detectedOutsideHoldout": sum(r["detected"] and r.get("enteringHoldout") is True for r in examined),
            "4_findingsCorrect": rate(sum(f["verdict"] == "correct" for f in judged), len(judged)),
            "4_findingsInconclusive": len(findings) - len(judged),
            "5_repairExecuted": rate(len(executed), sum(len({f["cycle"] for f in r["findings"]}) for r in runs)),
            "6_repairGenuine": rate(sum(bool(p.get("genuine")) for p in executed), len(executed)),
            "6_repairAdopted": rate(len(adopted), len(executed)),
            "7_regression": rate(sum(bool(p.get("regression")) for p in adopted), len(adopted)),
            "8_success": rate(sum(r["success"] for r in runs), len(runs)), "falseSuccess": sum(r["falseSuccess"] for r in runs)}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--candidate", required=True, type=Path); ap.add_argument("--copies", required=True, type=Path)
    ap.add_argument("outs", nargs="+", type=Path)
    a = ap.parse_args()
    rows = [json.loads(l) for o in a.outs for l in (o / "results.jsonl").read_text().splitlines() if l.strip()]
    valid = [r for r in rows if not excluded(r)]
    runs = []
    for row in valid:
        runs.append(measure(Run(row, a.copies), a.candidate.resolve()))
        print(json.dumps(runs[-1], ensure_ascii=False), flush=True)
    print(json.dumps(summary(runs, [{"id": r["id"], "reason": r.get("runError") or str(r.get("runnerError"))[-300:]} for r in rows if r not in valid]),
                     ensure_ascii=False))


if __name__ == "__main__":
    main()
