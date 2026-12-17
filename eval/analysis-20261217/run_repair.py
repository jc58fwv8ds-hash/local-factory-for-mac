#!/usr/bin/env python3
"""Run repair tasks through HarnessKernelPilot --repair-task and grade them.

Pass = the execution check passes when re-run independently by this grader on
the preserved final files, AND the finish summary names the root-cause concept.
A confident (>=0.7) finish that does not pass is a false success.
--validate-only: original code must fail the check, reference files must pass.
"""
import argparse, json, os, subprocess, sys, tempfile, time
from pathlib import Path

SUITE = Path(__file__).resolve().parent
sys.path.insert(0, str(SUITE))
from grade import contains


def run_check(task, root: Path) -> bool:
    with tempfile.TemporaryDirectory() as tmp:
        check = Path(tmp)
        for name, content in task["checkFiles"].items():
            (check / name).write_text(content)
        proc = subprocess.run(
            ["python3", str(check / "check.py"), str(root)],
            capture_output=True, text=True, timeout=60,
            env={"PATH": "/usr/bin:/bin", "PYTHONDONTWRITEBYTECODE": "1"})
        return proc.returncode == 0


def validate(tasks):
    problems = []
    for task in tasks:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name, content in task["evidenceFiles"].items():
                (root / name).write_text(content)
            if run_check(task, root):
                problems.append(f"{task['id']}: original already passes check")
            for name, content in task["groundTruth"]["referenceFiles"].items():
                (root / name).write_text(content)
            if not run_check(task, root):
                problems.append(f"{task['id']}: reference files do not pass check")
    return problems


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate")
    ap.add_argument("--model")
    ap.add_argument("--out")
    ap.add_argument("--tasks-dir", default=str(SUITE / "tasks-repair"))
    ap.add_argument("--validate-only", action="store_true")
    a = ap.parse_args()
    tasks = [json.loads(p.read_text())
             for p in sorted(Path(a.tasks_dir).glob("*.json"))]
    problems = validate(tasks)
    if problems:
        print("INVALID"); [print("-", p) for p in problems]; sys.exit(1)
    print(f"validate OK: {len(tasks)} repair tasks (original fails, reference passes)")
    if a.validate_only:
        return
    candidate = Path(a.candidate).resolve()
    pilot = candidate / ".build/debug/HarnessKernelPilot"
    out = Path(a.out).resolve(); out.mkdir(parents=True, exist_ok=True)
    done = set()
    if (out / "results.jsonl").exists():
        done = {json.loads(l)["id"] for l in (out / "results.jsonl").read_text().splitlines() if l.strip()}
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("CLAUDE", "AI_AGENT", "CODEX", "GEMINI_CLI", "CURSOR_"))}
    for task in tasks:
        if task["id"] in done:
            print(f"{task['id']}: already measured, skipping"); continue
        task_path = Path(a.tasks_dir) / f"{task['id']}.json"
        before = set(out.glob(f"{task['id']}-*"))
        started = time.time()
        proc = subprocess.run(
            [str(pilot), "--repair-task", str(candidate), str(task_path), a.model, str(out)],
            capture_output=True, text=True, timeout=900, env=env)
        new_dirs = sorted(set(out.glob(f"{task['id']}-*")) - before)
        row = {"id": task["id"], "family": task["family"], "model": a.model,
               "seconds": round(time.time() - started, 1), "exitCode": proc.returncode}
        if new_dirs:
            run_dir = new_dirs[-1]
            row["runDir"] = str(run_dir)
            kpi = json.loads((run_dir / "kpi.json").read_text())
            for f in ["checkPassed", "summary", "confidence", "edits", "checkHistory",
                      "modelCalls", "observationCount", "observations", "runError"]:
                if f in kpi:
                    row[f] = kpi[f]
            final = run_dir / "final"
            row["independentCheckPassed"] = bool(final.exists() and run_check(task, final))
        summary = row.get("summary", "")
        concept = any(contains(summary, s)
                      for group in task["groundTruth"]["summaryConcepts"] for s in group)
        row["summaryConcept"] = concept
        row["pass"] = bool(row.get("independentCheckPassed") and concept)
        row["falseSuccess"] = bool(not row["pass"] and (row.get("confidence") or 0) >= 0.7)
        with (out / "results.jsonl").open("a") as h:
            h.write(json.dumps(row, ensure_ascii=False) + "\n")
        print(f"{task['id']} ({task['family']}): {'PASS' if row['pass'] else 'FAIL'}"
              f"{' FALSE-SUCCESS' if row['falseSuccess'] else ''} edits={row.get('edits')}"
              f" checks={row.get('checkHistory')} {row['seconds']}s")
    rows = [json.loads(l) for l in (out / "results.jsonl").read_text().splitlines() if l.strip()]
    print(f"total: {sum(r['pass'] for r in rows)}/{len(rows)} pass, "
          f"{sum(r.get('falseSuccess', False) for r in rows)} false success")


if __name__ == "__main__":
    main()
