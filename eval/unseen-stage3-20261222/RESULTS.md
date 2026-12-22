# Unseen batch Stage 3 — results (2026-12-22)

Methodology, success definitions and stratification were fixed in `PREREGISTRATION.md` **before**
either run started (committed `bb742f6`). Nothing below changes those definitions.

## Raw numbers

| | current (HEAD) | baseline (`2e3079a`) |
|---|---|---|
| proxySuccess | **10/10 (100%)** | **9/10 (90%)** |
| testsPassed | 10/10 (100%) | 9/10 (90%) |
| falseSuccess | 0 | 0 |
| firstPass (MODEL_FIRST_PASS_PASS) | **9/10 (90%)** | **9/10 (90%)** |
| compilerRepair engaged | 1/1 (s-198), PASS | 0/0 |
| requirementReplan engaged | 0/0 | 1/1 (s-200), **FAIL** |
| evidence completeness (Level 1+2) | 2 claimed reverification drops (s-197, s-204) — both audited **OK** | N/A (field not visible on this binary, see Stage 2's methodology note) |
| single provenance | confirmed, one condition set for all 10 rows | confirmed, one condition set for all 10 rows |
| model calls total | 73 | 94 |
| model-seconds total | 2398s | 3006s |
| median wall time/task | 577s | 558s |

Full per-task rows: `results/results-current.jsonl`, `results/results-baseline-2e3079a.jsonl`.

For the first time in three stages, **first-pass rate is not 100%** on either variant (9/10 =
90%, closer to the suite's own ~75% target than Stage 1/2's 10/10, though still above it).

## Stratified breakdown (by the table fixed in PREREGISTRATION.md)

| Stratum | Task IDs | current | baseline |
|---|---|---|---|
| 密度の高い規則の同時実装 | s-196,198,200,202,203,204 | 6/6 | 5/6 (s-200 fails) |
| 本物のアルゴリズム | s-197,201,205 | 3/3 | 3/3 |
| 非対称な例外・カスケードルール | s-196,202 | 2/2 | 2/2 |
| reverificationによる誤削除リスク | s-199,203,204 | 3/3 | 3/3 |

## Finding #1: a real, complete, successful examiner-confirm → repair cycle (s-198, current)

For the first time across all three stages, the pipeline this program measures actually did its
full job on a genuine defect, start to finish:
1. The model's first proposal for s-198 (coupon stacking) did not compile
   (`modelFirstPass: MODEL_FIRST_PASS_FAIL`); `compilerRepair` fixed it (`MODEL_COMPILER_REPAIR_PASS`).
2. The compiling code passed every visible test, but implemented the percent-discount step in
   floating point (`Double`, `.rounded(.down)`), which the task's own spec ("端数は切り捨てる")
   makes fragile — a tiny representable-value error can floor a value one yen low.
3. The examiner's own hypothesis generation named exactly this risk
   (`examiner_counterexampleFloatingPointPrecisionLoss`) and confirmed it as a real finding.
4. `BatchExaminerStage.repair()` fixed it in round 1, rewriting the Double arithmetic to pure
   integer arithmetic (`p = p * (100 - percent) / 100`), which is mathematically equivalent for
   non-negative values and removes the precision risk entirely. Recorded in `examinerCycles`
   (cycle 1: `outcome: "applied round 1"`, `confirmed:
   ["examiner_counterexampleFloatingPointPrecisionLoss"]`).
5. A second, fresh examiner cycle re-examined the repaired code and found nothing further
   (`failuresNotConfirmed`) — the repair did not just satisfy the one failing test, a new
   independent check also came back clean.
6. Final: holdout PASS, `proxySuccess: true`, `falseSuccess: false`.

This is exactly the mechanism Stage 1 and Stage 2 were built to exercise and never did. It only
required Stage 3's density (6+ interacting rules, one of them numerically delicate) to actually
surface a defect the examiner could confirm and repair genuinely fix.

## Finding #2: baseline failed a task current passed (s-200) — reported, not yet attributed

Baseline's s-200 (CSV quote-aware parsing) ended `failed:replanRepeated`:
`modelFirstPass: MODEL_FIRST_PASS_FAIL`, the requirement-replan attempt also failed
(`modelRequirementReplan: MODEL_REQUIREMENT_REPLAN_FAIL`), and the replan loop reproduced the
same failing proposal (`failureClass: "Repeated failure (replan reproduced the previous
proposal)"`) — a genuine, confirmed failure (`environmentClassification` is `None`, not an
environment artifact). Current's s-200 run passed on the first attempt
(`modelFirstPass: MODEL_FIRST_PASS_PASS`).

**This is the first current-vs-baseline task-level outcome difference in the whole three-stage
program.** It is reported as exactly that — a single-run observation — and is **not** attributed
to today's session's fixes here, for the same reason s-187's single-run anecdote in Stage 2 was
not: `modelFirstPass` reflects the model's own raw first attempt, which a stochastic model can
vary run to run on a genuinely hard task (s-200 is a real quote-aware state-machine parser, the
kind of task 案C's analysis flagged as plausibly hard for this model). Confirming whether this is
a systematic harness-version effect or sampling variance needs the same N≥3-per-variant
reproducibility check already run for s-187 (`eval/unseen-stage2-20261220/REPRODUCIBILITY-s187-20261222.md`)
before any causal claim — not yet done for s-200, recorded as follow-up work.

## Finding #3: examiner/reverification engagement, confirmed again, with real evidence

`examinerCheck`/`examinerCycles` are populated on every current row (the `9218c5d` instrumentation
fix holds). Two reverification drops were claimed this run (s-197: an order mismatch in a
promoted-tier array; s-204: a boundary disagreement on the pending-order half-threshold) and both
were audited `OK` at evidence Level 1+2 — the drop mechanism that the s-171/s-166 fixes exist to
keep auditable is still working correctly under Stage 3's denser tasks.

## Methodology notes
- Both variants ran with zero `ENVIRONMENT_INVALID` rows; `preTaskHealthGate` did not need to
  block anything during these two runs (earlier health-gate blocks on this same machine earlier
  today are reported separately in the session report, not here — those attempts produced no
  rows and are not part of this measurement).
- `current`'s `candidateCommit` shows `+dirty`, from the same unrelated, intentionally-uncommitted
  GUI work noted in Stage 1/2 (`Sources/HarnessApp/Views/*.swift` etc.) — confirmed again not to
  affect this measurement (`HarnessKernelPilot` does not link `HarnessApp`).

## Not added to the cumulative count
These 20 task-runs are a separate, intentionally new "unseen batch," matching this project's
standing convention, not added to the cumulative 113/150 corpus.

## Recommendation for further work
1. **Reproduce s-200's divergence** (current vs baseline, N≥3 each) before any claim that today's
   fixes caused it, using the same procedure as s-187's reproducibility check.
2. **s-198's repair is the strongest finding yet for "does the examiner/repair pipeline add real
   value" — worth a few more tasks shaped like it** (a rule that is correct in spirit but fragile
   in a specific implementation technique: floating-point vs. integer arithmetic, mutable vs.
   value-type aliasing, etc.) to see if this generalizes or was a one-off.
3. First-pass rate (90%/90%) is closer to target than Stage 1/2 but still above ~75% — if a
   Stage 4 is warranted, push density further rather than add more strata.
