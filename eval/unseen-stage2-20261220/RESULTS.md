# Unseen batch Stage 2 — results (2026-12-20, session 5)

Methodology, success definitions and stratification were fixed in `PREREGISTRATION.md` **before**
either run started (committed `3ff9368`). Nothing below changes those definitions. Where this run
needed a methodology note not anticipated in advance, it is reported as a new, separate
observation, same convention as Stage 1.

## Raw numbers

| | current (HEAD) | baseline (`2e3079a`, pre-session4) |
|---|---|---|
| proxySuccess | **10/10 (100%)** | **10/10 (100%)** |
| testsPassed | 10/10 (100%) | 10/10 (100%) |
| falseSuccess | 0 | 0 |
| firstPass (MODEL_FIRST_PASS_PASS) | 10/10 (100%) | 10/10 (100%) |
| evidence completeness (Level 1+2) | 1 claimed reverification drop (s-193) — audited **OK** | N/A — no claimed drop (field not visible on this binary, see below) |
| single provenance | confirmed, one condition set for all 10 rows | confirmed, one condition set for all 10 rows |
| model calls total | 63 | 71 |
| model-seconds total | 1400s | 1593s |
| median wall time/task | 191s | 181s |

Full per-task rows: `results/results-current.jsonl`, `results/results-baseline-2e3079a.jsonl`.
Aggregate: `results/kpi-current.json`, `results/kpi-baseline-2e3079a.json` (unmodified `kpi.py`).

Note on provenance: `eval/provenance.py show` reports current's `candidateCommit` with a `+dirty`
suffix. This is the unrelated, intentionally-uncommitted GUI work sitting in the working tree
(`Sources/HarnessApp/Views/*.swift`, `HarnessTypography.swift`, `scripts/package_release.sh` —
out of scope for this session, left untouched per instruction). It does not affect this
measurement: `HarnessKernelPilot` does not link `HarnessApp` (same note `run_suite.py` already
carries), confirmed again here by the fact that the pilot binary's own sha256 is stable and the
suite freeze hash matches on both variants.

## Stratified breakdown (by the table fixed in PREREGISTRATION.md)

| Stratum | Task IDs | current | baseline |
|---|---|---|---|
| 複数箇所にまたがる修正 | s-186, s-191 | 2/2 | 2/2 |
| examinerの診断能力が必要 | s-188, s-189, s-190, s-192, s-195 | 5/5 | 5/5 |
| repairの部分採用が必要なケース | s-191 | 1/1 | 1/1 |
| 不変条件の独立検証が必要なケース | s-193 | 1/1 | 1/1 |
| reverificationによる誤削除リスクがあるケース | s-187, s-194 | 2/2 | 2/2 |

Every cell is again a tie. Unlike Stage 1, this is **not** because nothing happened underneath —
see below — but the outcome-level number (proxySuccess) still ties everywhere.

## Honest finding #1: the examiner genuinely engaged this time, substantively, but still found no
## real defect to repair on any of the 10 tasks

The instrumentation fix (commit `6fe8921`) makes this directly observable on **current** (not on
baseline — see the methodology note below): `examinerCheck` is present on all 10 rows, with real
generated hypotheses and counterexamples, not a pass-through. Two concrete examples:
- **s-187** (sales ranking, tie-break stratum): the examiner's own `assumptions` list independently
  generated almost exactly the `plausibleWrong` hypothesis this task was built around — "the
  developer flips the sort direction but leaves the tie-break as a plain string comparison,
  which puts \"10\" before \"9\"" — and tested it as a counterexample. Outcome: `failuresNotConfirmed`,
  because the model's actual first-pass code already used numeric comparison. The examiner was
  not a no-op here; it looked for exactly the right thing and correctly found nothing wrong.
- **s-193** (ledger invariant stratum): the examiner generated and then **dropped** one of its own
  test expectations (`examiner_refundThenWithdrawalUsesNewBalance`, written value 100 vs. an
  independently re-derived value of 300) via `reverifyExpectations`. Audited with
  `eval/examiner-audit-20261219/audit_evidence_completeness.py`: **OK**, Level 1+2 — the drop has
  a real, matching evidence file, not an unaudited disappearance (the failure shape commit
  `648411f`/`7002427` were written to prevent).
- Several tasks (s-188, s-189, s-190, s-192, s-193, s-194, s-195, on one or both variants) also
  triggered `recoveryActions` of the form `clauseReplan(...)` — the requirement-coverage/planning
  layer, a different pipeline stage than the examiner, also genuinely exercised by these more
  multi-part objectives (Stage 1 showed zero recovery actions of any kind on any task).

So, compared with Stage 1: the examiner and the planning-replan layer are both doing real,
non-trivial work on this suite. What did **not** happen on any of the 10 tasks, on either variant,
is the examiner confirming an actual defect that needed `BatchExaminerStage.repair()` to fix a real
behavioral mismatch. The one `repair()` call that did occur (next section) was not that.

## Honest finding #2: Stage 2 still did not hit its own ~75% first-pass target — 10/10 again

This has to be stated plainly rather than reframed: the suite was designed to resemble the real
corpus's ~75% first-pass difficulty, specifically to get the repair pipeline exercised on a real
mismatch. It did not — `modelFirstPass` is `MODEL_FIRST_PASS_PASS` on all 20 task-runs (10 tasks ×
2 variants), same as Stage 1. qwen4-rem5 solved all 10 harder tasks correctly on the first attempt
on both the current and the pre-session4 baseline build. This is evidence about the suite's
calibration, not a success to claim: task design intuition about "this should be hard enough" did
not match the model's actual capability on this particular set of 10 tasks. See "Recommendation
for further stages" below.

## A genuine current-vs-baseline difference was observed on s-187 — reported as a single-run
## anecdote, explicitly not claimed as proven

Baseline's run of s-187 (581s wall, 12 model calls — more than double every other task on either
variant) shows `recoveryActions: ["examinerRepair"]` and left behind real repair artifacts. The
model's first-pass proposal on **both** variants used the identical correct-but-unsafe comparator
`Int(a.code)! < Int(b.code)!` (force-unwrapping). On baseline, the examiner's follow-up cycles
flagged this as a robustness concern and `BatchExaminerStage.repair()` actually ran, rewriting it to:
```swift
if let aNum = Int(a.code), let bNum = Int(b.code) { return aNum < bNum }
return a.code < b.code
```
Both the pre- and post-repair code pass every visible and holdout test identically (this is a
defensive-coding change, not a correctness fix — the task's codes are always well-formed numeric
strings in every test, so the force-unwrap never actually crashes here). On **current**, the same
force-unwrapped code is present in the model's accepted result (confirmed by grepping
`result.json`), but the examiner's cycles concluded `failuresNotConfirmed` directly, with no
intervening repair.

**What this is**: a real, verified difference in what the examiner pipeline did between the two
builds on identical input code. **What this is not**: proof that today's session's fixes caused
it. This is a single run per variant with a stochastic model in the loop (examiner test generation
samples different hypotheses each run by design); without repeated trials on this exact task under
both conditions, run-to-run sampling variance in which counterexamples the examiner happens to
generate is a fully sufficient alternative explanation, and this report does not rule it out.
Recorded as a lead for a future reproducibility-focused measurement (chappy's own Stage-2 mandate
includes "reproducibility"), not as a finding about today's fixes' effect.

## Methodology note: the instrumentation fix only applies to builds at/after `6fe8921`

Baseline (`2e3079a`) predates the instrumentation fix, so its kpi rows never show `examinerCheck`
at all — not because the examiner did not run (the `recoveryActions: ["examinerRepair"]` on s-187
proves it did), but because that specific field was never copied into kpi.json on that binary. This
was anticipated in `PREREGISTRATION.md` and is not a new problem; it is the reason this report
reconstructs s-187's baseline detail from the run's raw `result.json`/evidence files under its
output directory rather than from `results.jsonl` alone, and the reason the "evidence completeness"
row above reads N/A for baseline rather than claiming a false "nothing happened."

## Not added to the cumulative count
These 20 task-runs are a separate, intentionally new "unseen batch," not added to the cumulative
113/150 corpus, matching this project's standing convention.

## Recommendation for further stages
1. **First-pass rate is the thing to fix next, not examiner engagement.** Examiner/planning
   engagement is now real and observable (finding #1); getting the actual repair-of-a-real-defect
   path exercised needs tasks where the model's first attempt fails more often, which two
   consecutive 10-task suites built by hand have not achieved. Candidates: deliberately reuse a
   shape already known to be hard for this model from this session's live scenarios (the
   Alpha/Gamma multi-key-sort-with-tie-break shape took 3 repair rounds to resolve in
   `PartialRepairNormalPathScenario`'s own measurements), or sample candidate tasks from this
   project's actual 150-task corpus's known ~25% first-pass-failure tail (never reusing the same
   task, but matching its difficulty shape) instead of authoring new tasks blind.
2. **Reproducibility, not single runs.** chappy's Stage 2 mandate names reproducibility
   explicitly. The s-187 anecdote above shows why: a single run cannot distinguish "today's fixes
   changed examiner behavior" from "the examiner sampled differently this time." Repeating the
   same task under the same condition N times (N ≥ 3) before comparing current vs. baseline would
   turn today's anecdote into either a real finding or a correctly-discarded one.
