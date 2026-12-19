#!/usr/bin/env python3
"""Generates every batch15-regression count the resume report quotes, from drops.jsonl —
chappy review 2026-12-20 01:07 (d)1: "集計値は手作業で記載するのではなく、監査ログから
自動生成してください". Nothing here is hand-typed; re-run this and paste its output.

Usage: python3 aggregate.py [path/to/drops.jsonl]
"""
import json
import math
import sys
from pathlib import Path


def binom_cdf(k, n, p):
    if p <= 0:
        return 1.0
    if p >= 1:
        return 1.0 if k == n else 0.0
    return sum(math.comb(n, i) * p**i * (1 - p) ** (n - i) for i in range(0, k + 1))


def one_sided_upper_95(k, n):
    """Exact Clopper-Pearson one-sided 95% upper confidence bound on a rate, for k events in n trials."""
    if n == 0:
        return None
    lo, hi = 0.0, 1.0
    for _ in range(200):
        mid = (lo + hi) / 2
        if binom_cdf(k, n, mid) > 0.05:
            lo = mid
        else:
            hi = mid
    return (lo + hi) / 2


def main():
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "drops.jsonl"
    rows = [json.loads(l) for l in path.read_text().splitlines() if l.strip()]
    task_rows = [r for r in rows if "dropCount" in r]
    event_rows = [r for r in rows if "eventType" in r]

    total_drops = sum(r["dropCount"] for r in task_rows)
    unauditable_tasks = [r["taskID"] for r in task_rows if not r.get("auditable", True)]
    unauditable_drops = sum(r["dropCount"] for r in task_rows if not r.get("auditable", True))

    equality_events = [e for e in event_rows if e["eventType"] == "equality-audit"]
    non_equality_events = [e for e in event_rows if e["eventType"] != "equality-audit"]

    pre_fix_task_ids = {r["taskID"] for r in task_rows if r.get("parserFixed") is False or r.get("temperatureFixed") is False}
    post_fix_task_ids = {r["taskID"] for r in task_rows if r.get("parserFixed") is True and r.get("temperatureFixed") is True}

    pre_fix_equality = [e for e in equality_events if e["taskID"] in pre_fix_task_ids]
    post_fix_equality = [e for e in equality_events if e["taskID"] in post_fix_task_ids]

    def fp_count(events):
        return sum(1 for e in events if e["classification"] == "false_positive")

    print(f"Total drops across all 9 tasks (sum of dropCount): {total_drops}")
    print(f"Unauditable tasks (no evidence files): {unauditable_tasks}, drops: {unauditable_drops}")
    print(f"Non-equality events excluded from false-positive-rate denominator: {len(non_equality_events)}"
          f" ({[e['testName'] + '/' + e['taskID'] for e in non_equality_events]})")
    print(f"Total genuinely audited equality-literal cases: {len(equality_events)}")
    print()
    print(f"Pre-fix binary (gen1/gen2/gen3 — old parser and/or old temperature), audited equality cases: "
          f"{len(pre_fix_equality)}, false positives: {fp_count(pre_fix_equality)}")
    for e in pre_fix_equality:
        print(f"  {e['taskID']}/{e['testName']}: written={e['written']!r} reference={e['referenceValue']!r} -> {e['classification']}")
    k, n = fp_count(pre_fix_equality), len(pre_fix_equality)
    if n:
        print(f"  rate: {k}/{n} = {k/n:.1%}, one-sided 95% upper bound: {one_sided_upper_95(k, n):.1%}")
    print()
    print(f"Post-fix binary (gen4 — parser and temperature both fixed), audited equality cases: "
          f"{len(post_fix_equality)}, false positives: {fp_count(post_fix_equality)}")
    for e in post_fix_equality:
        print(f"  {e['taskID']}/{e['testName']}: written={e['written']!r} reference={e['referenceValue']!r} -> {e['classification']}")
    k, n = fp_count(post_fix_equality), len(post_fix_equality)
    if n:
        print(f"  rate: {k}/{n} = {k/n:.1%}, one-sided 95% upper bound: {one_sided_upper_95(k, n):.1%}")
    print()
    k, n = fp_count(equality_events), len(equality_events)
    print(f"Combined (pre-fix + post-fix) audited equality cases: {n}, false positives: {k}")
    print(f"  rate: {k}/{n} = {k/n:.1%}, one-sided 95% upper bound: {one_sided_upper_95(k, n):.1%}")


if __name__ == "__main__":
    main()
