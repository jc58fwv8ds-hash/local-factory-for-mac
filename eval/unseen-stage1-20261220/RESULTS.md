# Unseen batch Stage 1 — results (2026-12-20, session 5)

Methodology, success definitions and stratification were fixed in `PREREGISTRATION.md` **before**
either run started (committed `20c8616`, before any live task ran). Nothing below changes those
definitions; where this run turned out to need a methodology note not anticipated in advance
(the sandbox/worktree-location issue, and the no-examiner-engagement finding), it is reported as
a new, separate observation, not folded into a redefinition of success.

## Raw numbers

| | current (HEAD) | baseline (`2e3079a`, pre-session4) |
|---|---|---|
| proxySuccess | **10/10 (100%)** | **10/10 (100%)** |
| testsPassed | 10/10 (100%) | 10/10 (100%) |
| falseSuccess | 0 | 0 |
| firstPass (MODEL_FIRST_PASS_PASS) | 10/10 (100%) | 10/10 (100%) |
| evidence completeness (Level 1+2) | N/A — no reverification drop claimed on any task | N/A — same |
| single provenance | confirmed, one condition set for all 10 rows (`eval/provenance.py show`) | confirmed, one condition set for all 10 rows |
| model calls total | 54 | 68 |
| model-seconds total | 1069s | 1350s |
| median wall time/task | 164s | 173s |

Full per-task rows: `results/results-current.jsonl`, `results/results-baseline-2e3079a.jsonl`.
Aggregate: `results/kpi-current.json`, `results/kpi-baseline-2e3079a.json` (`eval/b5-runner/kpi.py`,
unmodified — the suite's own success definitions, not a bespoke aggregator written for this run).

## Stratified breakdown (by the table fixed in PREREGISTRATION.md)

| Stratum | Task IDs | current | baseline |
|---|---|---|---|
| 単純な修正 | s-176, s-177, s-185 | 3/3 | 3/3 |
| 複数箇所にまたがる修正 | s-178, s-179, s-182 | 3/3 | 3/3 |
| examinerの診断能力が必要 | s-180, s-181 | 2/2 | 2/2 |
| repairの部分採用が必要なケース | s-182 | 1/1 | 1/1 |
| 不変条件の独立検証が必要なケース | s-183 | 1/1 | 1/1 |
| reverificationによる誤削除リスクがあるケース | s-184 | 1/1 | 1/1 |

Every cell is a tie. There is no per-stratum differential to report, for a specific and important
reason below.

## The central, honest finding: neither run ever exercised the mechanism under test

Across all 20 task-runs (10 tasks × 2 variants), **`examinerCheck` is absent from every single
row.** The model's first proposal satisfied every task's visible acceptance tests immediately
(`modelFirstPass: MODEL_FIRST_PASS_PASS`, all 20), so the harness never escalated into the
independent-examiner / reverification / repair pipeline at all — the exact code paths this
session's three earlier commits changed or added live tests for (`diagnoseOnce`'s retry/discard,
the Alpha/Gamma partial-adopt attempts, the evidence-completeness tooling).

This means: **Stage 1, as designed, measured general coding capability parity on 10 new tasks, not
whether today's P0 fixes changed anything.** The tasks were deliberately built around dimensions
the examiner/repair pipeline is supposed to catch (rounding vs. truncation, tie-break rules,
duplicated cross-file bounds, a cap easy to forget) — and in every single case, the model simply
got the fix right on the first try, from the request text and the visible acceptance test alone,
without ever needing the independent examiner to catch a mismatch or the repair loop to retry. 10/10
vs. 10/10 is a true tie, but it is a tie on a measurement that turned out not to probe what it was
built to probe. Reporting this as "no regression, no improvement" without this caveat would
overstate what was actually measured.

## A real infrastructure finding, caught and fixed before trusting any number

The first baseline attempt (git worktree at `/private/tmp/claude-501/baseline-2e3079a`) reported
**0/10, all `failed:compile`** — i.e. the exact shape of a false negative, not a real result. The
isolated build's own receipt showed the actual error: `"couldn't determine the current working
directory"`, a sandbox/path issue, not a Swift compiler error from any task's own code. This matches
the project's established convention of distrusting a too-clean failure pattern instead of reporting
it (same spirit as the session 4 report's `stableIntegrity` contamination catch). Cause: the sandboxed
isolated build environment does not tolerate a candidate checkout under `/private/tmp/...`; every
other worktree in this repo already lives under `~/Tools/` as a sibling of the main checkout
(`git worktree list` showed this convention already in place), which this session's first attempt
did not follow. Fixed by recreating the worktree at `/Users/yuta/Tools/local-factory-baseline-2e3079a`
(sibling location, matching existing convention) — confirmed first on a single task (`s-176`, passed),
then the full, clean 10-task run reported above. The failed first attempt's output was discarded
entirely (not included in any number above, and not committed as evidence — it measured
nothing real).

## Not added to the cumulative count
These 20 task-runs (10 tasks × 2 variants) are a separate, intentionally new "unseen batch" and are
**not** added to the cumulative 113/150 corpus, matching this project's standing convention for
batch work that is not part of that specific frozen corpus.

## Recommendation for Stage 2
Stage 2 (chappy's own progression table: 10–15 tasks, stratified evaluation + reproducibility) should
deliberately include tasks the model is NOT expected to solve correctly on the first attempt — only
then will a run actually exercise the examiner/diagnosis/repair pipeline these last three sessions'
fixes live in, and only then will a current-vs-baseline comparison carry any signal about whether
those fixes help. Candidates: reuse the harder shape from this session's Alpha/Gamma attempts (a
second bug that plausibly resists the first pass), or task difficulty closer to the real corpus's
~75% first-pass rate rather than tasks pinned to a single clean boundary fix.

## Correction (2026-12-20, session 5): "examiner never engaged" was partly a measurement artifact

Before designing Stage 2, a live one-task smoke re-check (s-176 only, current HEAD, not a re-run of
this suite's reported numbers) found that `SuiteTaskRunner.swift`'s kpi.json field-copy list
(`run()`, the loop building `kpi` from `result.json`) never included `examinerCheck` or any other
examiner-stage field (`examinerExaminations`, `examinerLowRiskSample`, `examinerAnchorRepair`,
`gatedChecks`, `planContractGaps`). This means **no kpi.json row, from this run or any earlier one
using this runner, could ever show whether the examiner engaged** — its absence from a row was
structurally guaranteed regardless of what actually happened inside `TaskOrchestrator.runTask`.

Re-running s-176 after adding those fields to the copy list (`HarnessKernelPilot` rebuilt from the
current branch) shows `examinerCheck` populated with a real examination: `outcome: "examinerPassed"`,
six assumption/counterexample pairs generated and tested, ten examiner-authored probe tests pruned
after not confirming a defect. **The examiner pipeline did run on this task** — TaskOrchestrator's own
gating (`risky = !(task.gatedChecks ?? false) || ...`) is unconditionally `true` whenever
`--gated` is not passed (the configuration both Stage 1 variants used), so `BatchExaminerStage.followUp`
runs on every task that reaches `testsPassed`, not only risk-flagged ones.

What this changes and what it does not:
- It does **not** change any reported number above (proxySuccess, falseSuccess, firstPass, the
  stratified table) — those came from holdout-test pass/fail, which this kpi-field gap never touched.
- It **does** retract the literal claim "the harness never escalated into the independent-examiner
  ... pipeline at all." The examiner stage executed on these tasks; it correctly found nothing to
  flag, which is a different (and weaker) statement than never running.
- The underlying Stage 2 recommendation still holds, for a narrower reason than originally stated:
  Stage 1's tasks gave the examiner nothing to *confirm as a real defect*, not nothing to *examine*.
  Stage 2 still needs tasks where the model's first proposal is actually wrong in a way the visible
  tests miss, so the examiner's follow-up/repair path (not just its harmless pass-through) is
  exercised and measurable.
- The instrumentation fix (`Sources/HarnessKernelPilot/SuiteTaskRunner.swift`) is committed separately,
  before Stage 2, so Stage 2's own results can actually show examiner engagement instead of repeating
  this gap.
