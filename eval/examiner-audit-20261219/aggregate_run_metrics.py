#!/usr/bin/env python3
"""Aggregates examiner activation-value metrics across a directory of suite-task result.json
files: added time (examiner on vs off/gated-skip), reverified-drop counts per task, and the
low-risk sample's own outcome distribution (what the examiner WOULD have found in the
gate-skipped group, for the fraction LowRiskSampling actually sampled).

This reads only what the harness itself already recorded (examinerCheck, examinerExaminations,
examinerLowRiskSample, gatedChecks, modelUsage) — no reference implementations, no rebuilding;
it answers "what did running/skipping/sampling the examiner actually cost or catch", not
"was each decision correct" (that needs audit_false_positives.py / audit_repair_regression.py).

kpi.json (SuiteTaskRunner's own whitelisted summary: id, seconds, holdout, falseSuccess, ...)
and result.json (the full BatchRunRecord dump: examinerCheck, examinerExaminations,
examinerLowRiskSample, gatedChecks, ...) are two different files in the same run directory —
neither has every field this script needs, so each run is given as the DIRECTORY containing
both, and they are merged (result.json's keys win on overlap, there should be none).

Usage:
  python3 aggregate_run_metrics.py <run-dir> [<run-dir> ...]
  python3 aggregate_run_metrics.py --glob "/tmp/batch15-regression-20261219/s-*"
"""
import argparse
import glob
import json
import statistics
import sys
from pathlib import Path


def load(run_dir: Path):
    merged = {}
    for name in ("kpi.json", "result.json"):
        f = run_dir / name
        if not f.exists():
            continue
        try:
            merged.update(json.loads(f.read_text()))
        except (OSError, json.JSONDecodeError) as e:
            print(f"skip {f}: {e}", file=sys.stderr)
    if not merged:
        print(f"skip {run_dir}: no kpi.json or result.json found", file=sys.stderr)
        return None
    return merged


def reverified_count(record: dict) -> int:
    total = len(((record.get("examinerCheck") or {}).get("reverified")) or {})
    for entry in record.get("examinerExaminations") or []:
        total += len(entry.get("reverified") or {})
    return total


def row(record: dict, path: Path):
    check = record.get("examinerCheck") or {}
    sample = record.get("examinerLowRiskSample") or {}
    return {
        "path": str(path),
        "id": record.get("id"),
        "seconds": record.get("seconds"),
        "modelUsageSeconds": (record.get("modelUsage") or {}).get("seconds"),
        "gatedChecks": record.get("gatedChecks"),
        "examinerOutcome": check.get("outcome"),
        "examinerElapsedSeconds": check.get("elapsedSeconds"),
        "reverifiedDrops": reverified_count(record),
        "lowRiskSampleOutcome": sample.get("outcome"),
        "holdout": record.get("holdout"),
        "falseSuccess": record.get("falseSuccess"),
    }


def summarize(rows: list):
    def stats(values):
        values = [v for v in values if v is not None]
        if not values:
            return None
        return {"n": len(values), "mean": round(statistics.mean(values), 1),
                "median": round(statistics.median(values), 1), "min": round(min(values), 1), "max": round(max(values), 1)}

    examiner_ran = [r for r in rows if r["examinerOutcome"] is not None]
    gate_skipped = [r for r in rows if r["gatedChecks"] and str(r["gatedChecks"]).startswith("skipped")]
    sampled = [r for r in rows if r["lowRiskSampleOutcome"] is not None]

    sample_dist = {}
    for r in sampled:
        sample_dist[r["lowRiskSampleOutcome"]] = sample_dist.get(r["lowRiskSampleOutcome"], 0) + 1
    sample_miss_rate = None
    if sampled:
        would_have_found = sum(c for outcome, c in sample_dist.items() if outcome == "confirmed")
        sample_miss_rate = would_have_found / len(sampled)

    return {
        "totalRuns": len(rows),
        "secondsAllRuns": stats(r["seconds"] for r in rows),
        "secondsExaminerRan": stats(r["seconds"] for r in examiner_ran),
        "secondsGateSkipped": stats(r["seconds"] for r in gate_skipped),
        "examinerElapsedSecondsWhenRan": stats(r["examinerElapsedSeconds"] for r in examiner_ran),
        "totalReverifiedDrops": sum(r["reverifiedDrops"] for r in rows),
        "runsWithAtLeastOneReverifiedDrop": sum(1 for r in rows if r["reverifiedDrops"] > 0),
        "lowRiskSampled": len(sampled),
        "lowRiskSampleOutcomeDistribution": sample_dist,
        "lowRiskSampleMissRate": sample_miss_rate,
        "falseSuccessCount": sum(1 for r in rows if r.get("falseSuccess")),
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="*", type=Path)
    ap.add_argument("--glob", help="glob pattern, alternative to listing paths")
    args = ap.parse_args()
    paths = list(args.paths)
    if args.glob:
        paths += [Path(p) for p in glob.glob(args.glob)]
    if not paths:
        sys.exit("no result.json paths given (use positional args or --glob)")

    rows = []
    for path in paths:
        record = load(path)
        if record is not None:
            rows.append(row(record, path))

    for r in rows:
        print(json.dumps(r, ensure_ascii=False))
    print(json.dumps({"summary": True, **summarize(rows)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
