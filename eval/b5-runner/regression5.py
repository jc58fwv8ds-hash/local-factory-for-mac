#!/usr/bin/env python3
"""Regression sample after a harness change (Sakana review, 2026-12-17).

Picks N tasks at random from the pool of previously passing frozen tasks
(proxySuccess in work/*-run-*/results.jsonl), re-runs each through run_suite.py
(--only, frozen suite, same model), and prints a summary. The point is catching a
harness change that breaks tasks that used to pass, not re-measuring success rate:
results are recorded next to the change, never added to the cumulative rate.

  python3 eval/b5-runner/regression5.py --candidate . --out work/regression5-YYYYMMDD \
      --model "backburner:rem5:$HOME/Models/.../....gguf" [--seed 20261217] [--count 5] [--examiner]
  python3 eval/b5-runner/regression5.py --list-only [--seed N]   # show the pool and the sample

Build first (swift build --build-system native): run_suite.py refuses a pilot older
than the sources. One run per task, no retries; environment-invalid rows are
reported as such, not as regressions.
"""
import argparse, json, random, subprocess, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
EVAL = HERE.parent
ROOT = EVAL.parent


def suite_of(task_id):
    """The frozen suite directory that holds this task id, if any."""
    for tasks in sorted(EVAL.glob("realistic*/tasks")):
        if (tasks / f"{task_id}.json").exists():
            return tasks.parent.name
    return None


def passing_pool():
    """Task ids that passed (proxySuccess) in any recorded batch run, with their suite."""
    passed = {}
    for results in sorted(ROOT.glob("work/*-run-*/results.jsonl")):
        for line in results.read_text().splitlines():
            if not line.strip():
                continue
            row = json.loads(line)
            if row.get("proxySuccess") and row.get("id"):
                suite = suite_of(row["id"])
                if suite:
                    passed[row["id"]] = suite
    return passed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", default=".")
    ap.add_argument("--out")
    ap.add_argument("--model")
    ap.add_argument("--seed", type=int, default=20261217)
    ap.add_argument("--count", type=int, default=5)
    ap.add_argument("--timeout", type=int, default=600)
    ap.add_argument("--examiner", action="store_true")
    ap.add_argument("--list-only", action="store_true")
    a = ap.parse_args()

    pool = passing_pool()
    ids = sorted(pool)
    if len(ids) < a.count:
        sys.exit(f"passing pool has {len(ids)} tasks, need {a.count}")
    sample = random.Random(a.seed).sample(ids, a.count)
    print(f"pool: {len(ids)} previously passing tasks; seed {a.seed}; sample: "
          + ", ".join(f"{tid} ({pool[tid]})" for tid in sample), flush=True)
    if a.list_only:
        return
    if not a.out or not a.model:
        sys.exit("--out and --model are required unless --list-only")

    out = Path(a.out).resolve()
    summary = []
    for tid in sample:
        suite = pool[tid]
        run_out = out / f"{suite}-{tid}"
        cmd = [sys.executable, str(HERE / "run_suite.py"), "--candidate", a.candidate,
               "--suite", suite, "--out", str(run_out), "--only", tid,
               "--model", a.model, "--timeout", str(a.timeout)]
        if a.examiner:
            cmd.append("--examiner")
        print(f"{tid}: running ({suite})", flush=True)
        subprocess.run(cmd, cwd=ROOT)
        rows = []
        results = run_out / "results.jsonl"
        if results.exists():
            rows = [json.loads(l) for l in results.read_text().splitlines() if l.strip()]
        row = rows[-1] if rows else {}
        if row.get("environmentClassification") == "ENVIRONMENT_INVALID" or "environmentInvalid" in str(row.get("runError", "")):
            verdict = "ENVIRONMENT_INVALID"
        elif row.get("proxySuccess"):
            verdict = "PASS"
        elif row:
            verdict = f"FAIL phase={row.get('phase')} holdout={row.get('holdout')}"
        else:
            verdict = "NO RESULT (runner did not record a row)"
        summary.append((tid, suite, verdict, round(row.get("wallSeconds", 0))))
        print(f"{tid}: {verdict}", flush=True)

    print("\nregression sample summary (seed %d):" % a.seed)
    for tid, suite, verdict, seconds in summary:
        print(f"  {tid} ({suite}): {verdict} {seconds}s")
    passed = sum(1 for _, _, v, _ in summary if v == "PASS")
    print(f"{passed}/{len(summary)} still pass")


if __name__ == "__main__":
    main()
