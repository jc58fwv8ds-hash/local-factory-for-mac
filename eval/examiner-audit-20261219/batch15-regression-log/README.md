# batch15 regression remeasure: structured audit log

**Provenance (important, per chappy review 2026-12-20 01:07 (e)5 / (d)1):** the raw evidence
files (`work/b5r-s-*`, `/tmp/batch15-regression-20261219/*`) were deleted after the remeasure
completed, per this project's standing cleanup protocol ("test data is deleted after use") —
*before* the count inconsistencies in the resume report were caught. `drops.jsonl` is therefore
a **reconstruction** of every `aggregate_run_metrics.py` / `audit_false_positives.py` invocation
actually run against the live evidence that session (each JSON line here is transcribed
verbatim from that tool's real output, not re-derived or estimated), not a fresh re-run against
the original files. This is as good as this specific batch's record can be made after the fact.

**Going forward, evidence must not be deleted until the structured log is written and the
report's numbers are generated from it** — chappy review (e)5's principle ("examinerによる削除を
実行する場合、証拠が保存されない状態で実行しない") is being read here as: a run's drop evidence
and audit results must reach a durable log like this one before the run's raw directories are
cleaned up, not after.

## What went wrong in the hand-typed report (now fixed by `aggregate.py` reading this log instead)

- Total drops: hand-typed as 22; the per-task table's own numbers actually summed to **19**
  (7+2+1+0+0+1+5+0+3).
- Audited equality cases: hand-typed as 15; summed to **12** if s-167 is counted as contributing
  2 audited cases — but s-167's `examiner_CanFulfillOrderTotalInvariant` was never a valid
  audit target at all (the parser bug swept a non-equality invariant test into drop evaluation;
  there is no written-equality literal to compare against a reference value), so the correct
  count of genuinely audited equality cases is **11** (s-167:1, s-168:1, s-172:1, s-173:5,
  s-175:3).
- "Post-fix, false_positive-free" count: hand-typed as 13 and wrongly included s-168, which the
  same report's own progress table correctly lists as running on the pre-fix (gen3) binary.
  Excluding s-168 correctly, the real post-fix audited count is **9** (s-172:1, s-173:5,
  s-175:3), still 0 false positives among those 9 — see `aggregate.py`'s output for the
  Clopper-Pearson confidence interval on that 0/9, which is wider (less conclusive) than the
  wrong 0/13 framing implied.

## Files

- `drops.jsonl`: one line per task-level summary, plus one line per individual drop event,
  tagged with `runID`, `binaryGen`/`parserFixed`/`temperatureFixed`, `taskID`, `testName`,
  `written`, `referenceValue`, `classification`, and (for the one non-equality event) a note
  explaining why it is excluded from the false-positive-rate denominator.
- `aggregate.py`: reads `drops.jsonl` and prints every count this document and the resume
  report quote — nothing in the report should be hand-typed from here on; re-run this script
  and paste its output.
