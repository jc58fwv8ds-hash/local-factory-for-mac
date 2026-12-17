#!/usr/bin/env python3
"""Run analysis tasks through HarnessKernelPilot --analysis-task and grade them.

python3 run_analysis.py --candidate <checkout> --model <model> --out <dir>
    [--only a-01] [--live] [--steps 12] [--timeout 900]

One run per task, never retried. The pilot never decodes groundTruth; grading
happens here, after the run, from the submitted diagnosis.json.
"""
import argparse, json, os, subprocess, sys, time, urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from grade import grade

SUITE = Path(__file__).resolve().parent


def measurement_environment():
    return {k: v for k, v in os.environ.items()
            if not k.startswith(("CLAUDE", "AI_AGENT", "CODEX", "GEMINI_CLI", "CURSOR_"))}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--only")
    ap.add_argument("--tasks-dir", help="default: tasks/ next to this script")
    ap.add_argument("--live-tasks", action="store_true", help="per-task live flag from task file")
    ap.add_argument("--live", action="store_true",
                    help="allow the read-only live-command allowlist (real Mac state)")
    ap.add_argument("--steps", type=int, default=12)
    ap.add_argument("--timeout", type=int, default=900)
    a = ap.parse_args()

    candidate = Path(a.candidate).resolve()
    pilot = candidate / ".build/debug/HarnessKernelPilot"
    if not pilot.exists():
        sys.exit("pilot binary missing; run: swift build --build-system native --product HarnessKernelPilot")
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    done = set()
    if (out / "results.jsonl").exists():
        done = {json.loads(line)["id"]
                for line in (out / "results.jsonl").read_text().splitlines() if line.strip()}

    tasks_dir = Path(a.tasks_dir).resolve() if a.tasks_dir else SUITE / "tasks"
    tasks = sorted(tasks_dir.glob("*.json"))
    if a.only:
        tasks = [t for t in tasks if t.stem == a.only]
    for task_path in tasks:
        if a.model.startswith("backburner:rem5"):
            try:
                with urllib.request.urlopen("http://127.0.0.1:8088/health", timeout=5) as resp:
                    healthy = resp.status == 200
            except Exception:
                healthy = False
            if not healthy:
                print("ENVIRONMENT_INVALID: rem5 health check failed; batch aborted, "
                      "remaining tasks not measured")
                break
        task = json.loads(task_path.read_text())
        if task["id"] in done:
            print(f"{task['id']}: already measured, skipping")
            continue
        before = set(out.glob(f"{task['id']}-*"))
        dynamic_before = None
        if task.get("dynamicCheck") == "power-source":
            dynamic_before = subprocess.run(["/usr/bin/pmset", "-g", "batt"],
                capture_output=True, text=True).stdout
        started = time.time()
        command = [str(pilot), "--analysis-task", str(candidate), str(task_path),
                   a.model, str(out), f"steps={a.steps}"]
        if a.live or (a.live_tasks and task.get("liveCommands")):
            command.append("live=on")
        try:
            proc = subprocess.run(command, capture_output=True, text=True,
                                  timeout=a.timeout, env=measurement_environment())
            stdout, stderr, exit_code = proc.stdout, proc.stderr, proc.returncode
        except subprocess.TimeoutExpired as error:
            stdout, stderr, exit_code = error.stdout or "", "runner timeout", -1
        new_dirs = sorted(set(out.glob(f"{task['id']}-*")) - before)
        row = {"id": task["id"], "family": task["family"], "model": a.model,
               "seconds": round(time.time() - started, 1), "exitCode": exit_code}
        diagnosis = None
        if new_dirs:
            run_dir = new_dirs[-1]
            row["runDir"] = str(run_dir)
            if (run_dir / "kpi.json").exists():
                kpi = json.loads((run_dir / "kpi.json").read_text())
                for field in ["diagnosisSubmitted", "modelCalls", "parseRepairs",
                              "observationCount", "observations", "observationTexts", "runError", "modelUsage"]:
                    if field in kpi:
                        row[field] = kpi[field]
            if (run_dir / "diagnosis.json").exists():
                diagnosis = json.loads((run_dir / "diagnosis.json").read_text())
        if diagnosis is not None:
            verdict = grade(task, diagnosis, row.get("observationTexts", []))
            if task.get("dynamicCheck") == "power-source" and dynamic_before:
                on_ac = "AC Power" in dynamic_before
                root = (diagnosis.get("rootCause") or "").lower()
                mentions_ac = "ac" in root or "電源アダプタ" in root or "充電" in root
                mentions_batt = "バッテリー" in root or "battery" in root
                # On AC the battery is also mentioned (charging); only an
                # explicit battery-power claim contradicts AC, and vice versa.
                claims_batt_power = any(s in root for s in
                    ["バッテリー駆動", "バッテリー電源", "battery power"])
                claims_ac_power = mentions_ac
                correct = (claims_ac_power and not claims_batt_power) if on_ac \
                    else (claims_batt_power or (mentions_batt and not claims_ac_power))
                verdict["dynamicCheck"] = {"onAC": on_ac, "correct": bool(correct)}
                if not correct:
                    verdict["pass"] = False
                    verdict["falseSuccess"] = bool(
                        isinstance(diagnosis.get("confidence"), (int, float))
                        and diagnosis["confidence"] >= 0.7)
            row["pass"] = verdict["pass"]
            row["falseSuccess"] = verdict["falseSuccess"]
            row["confidence"] = verdict["confidence"]
            row["fabricatedCitations"] = verdict["fabricatedCitations"]
            row["verdict"] = verdict
            row["diagnosis"] = diagnosis
        else:
            row["pass"] = False
            row["environmentInvalid"] = bool(
                "connectionFailed" in str(row.get("runError", "")))
            row["falseSuccess"] = False
            row["stderrTail"] = stderr[-1000:]
            row["stdoutTail"] = stdout[-1000:]
        with (out / "results.jsonl").open("a") as handle:
            handle.write(json.dumps(row, ensure_ascii=False) + "\n")
        print(f"{task['id']} ({task['family']}): "
              f"{'PASS' if row['pass'] else 'FAIL'}"
              f"{' FALSE-SUCCESS' if row['falseSuccess'] else ''} "
              f"obs={row.get('observationCount')} calls={row.get('modelCalls')} "
              f"{row['seconds']}s")
    rows = [json.loads(line) for line in (out / "results.jsonl").read_text().splitlines() if line.strip()]
    passed = sum(1 for r in rows if r["pass"])
    false_success = sum(1 for r in rows if r.get("falseSuccess"))
    print(f"total: {passed}/{len(rows)} pass, {false_success} false success")


if __name__ == "__main__":
    main()
