#!/usr/bin/env python3
"""Run current and baseline alternately, one task at a time, through the unchanged eval/b5-runner/run_suite.py.

python3 run_pairs.py --current <checkout> --baseline <checkout> --out <dir> [--tasks s-206,s-207] [--rep 0]

Order: tasks by ID; within a task the variant that goes first alternates (task index + rep even: current first), so
drift of the machine and the model server's prompt cache do not favour one variant.
Before every run: wait for AC power and for the model server, then append the machine state to <out>/environment.jsonl.
A row kpi.py excludes (environmentInvalid, runnerError) stays in its results.jsonl; the task is run again in
<variant>-retry1, then -retry2 (run_suite.py never re-runs an ID that has a row). A measured failure is never run again.
While a task runs, every version of examiner-tests.swift is copied to <out>/examiner-tests/<run>/<k>.swift: the harness
overwrites that file in the second examiner cycle, and metric 4 needs the tests of each cycle."""
import argparse, json, shutil, subprocess, sys, threading, time, urllib.request
from pathlib import Path

SUITE = Path(__file__).resolve().parent.parent
RUNNER = SUITE.parent / "b5-runner/run_suite.py"
MODEL = f"backburner:rem5:{Path.home()}/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
HEALTH = "http://127.0.0.1:8088/health"
RETRIES = 2


def shell(command): return subprocess.run(command, shell=True, capture_output=True, text=True).stdout.strip()
def on_ac(): return "AC Power" in shell("pmset -g batt")


def server_ok():
    try:
        with urllib.request.urlopen(HEALTH, timeout=5) as r: return r.status == 200
    except OSError: return False


def wait_until(check, what, log):
    if check(): return
    log({"event": "waiting", "for": what})
    while not check(): time.sleep(30)
    log({"event": "resumed", "for": what})


def watch(runs, copies, stop):
    seen = {}
    while True:
        last = stop.is_set()
        for f in runs.glob("*/**/examiner-tests.swift"):
            try: state = (f.stat().st_mtime_ns, f.stat().st_size)
            except OSError: continue
            if seen.get(f) == state: continue
            seen[f] = state
            target = copies / f.relative_to(runs).parts[0]
            target.mkdir(parents=True, exist_ok=True)
            shutil.copy2(f, target / f"{len(list(target.glob('*.swift'))) + 1}.swift")
        if last: return
        stop.wait(2)


def excluded(row):
    """The rows kpi.py leaves out of its rates."""
    return ("runnerError" in row or row.get("environmentClassification") == "ENVIRONMENT_INVALID"
            or "environmentInvalid" in str(row.get("runError", "")))


def run_once(candidate, out, tid, copies):
    done = {json.loads(l)["id"] for l in (out / "results.jsonl").read_text().splitlines()} if (out / "results.jsonl").exists() else set()
    if tid not in done:
        stop = threading.Event()
        # Runs of this <out> that already exist were copied when they ran.
        (out / "runs").mkdir(parents=True, exist_ok=True)
        before = {p.name for p in (out / "runs").iterdir()}
        staged = out / ".watch"
        watcher = threading.Thread(target=watch, args=(out / "runs", staged, stop))
        watcher.start()
        try:
            code = subprocess.run([sys.executable, str(RUNNER), "--candidate", str(candidate), "--out", str(out), "--model", MODEL,
                                   "--suite", SUITE.name, "--only", tid]).returncode
        finally:
            stop.set(); watcher.join()
        for run in staged.iterdir() if staged.exists() else []:
            if run.name not in before: shutil.copytree(run, copies / run.name, dirs_exist_ok=True)
        shutil.rmtree(staged, ignore_errors=True)
        if code != 0: sys.exit(f"run_suite.py refused {tid} in {out} (exit {code})")
    return next(r for r in map(json.loads, (out / "results.jsonl").read_text().splitlines()) if r["id"] == tid)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--current", required=True, type=Path); ap.add_argument("--baseline", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path); ap.add_argument("--tasks"); ap.add_argument("--rep", type=int, default=0)
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    out = a.out.resolve()
    candidates = {"current": a.current.resolve(), "baseline": a.baseline.resolve()}

    def log(entry):
        with open(out / "environment.jsonl", "a") as f:
            f.write(json.dumps({"at": time.strftime("%FT%T%z"), **entry}, ensure_ascii=False) + "\n")

    every = [p.stem for p in sorted((SUITE / "tasks").glob("s-*.json"))]
    chosen = a.tasks.split(",") if a.tasks else every
    for tid in chosen:
        first = "current" if (every.index(tid) + a.rep) % 2 == 0 else "baseline"
        for variant in (first, "baseline" if first == "current" else "current"):
            for attempt in range(RETRIES + 1):
                wait_until(on_ac, "AC power", log); wait_until(server_ok, "model server", log)
                log({"event": "start", "id": tid, "variant": variant, "attempt": attempt, "power": shell("pmset -g batt | head -1"),
                     "load": shell("sysctl -n vm.loadavg"), "swap": shell("sysctl -n vm.swapusage"),
                     "topCPU": shell("ps -Aro %cpu,comm | sed -n 2,6p").splitlines()})
                row = run_once(candidates[variant], out / (variant + (f"-retry{attempt}" if attempt else "")), tid, out / "examiner-tests")
                log({"event": "end", "id": tid, "variant": variant, "attempt": attempt, "phase": row.get("phase"),
                     "excluded": excluded(row), "reason": row.get("runError") or str(row.get("runnerError", ""))[-300:]})
                print(f"{tid} {variant} attempt {attempt}: success={row.get('proxySuccess')} firstPass={row.get('modelFirstPass')} "
                      f"excluded={excluded(row)}", flush=True)
                if not excluded(row): break
                time.sleep(120)


if __name__ == "__main__":
    main()
