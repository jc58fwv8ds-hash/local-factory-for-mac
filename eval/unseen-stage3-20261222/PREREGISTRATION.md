# Unseen batch Stage 3 — pre-registered methodology (written BEFORE any run)

Stage 1 and Stage 2 both hit 10/10 (current and baseline tied, model solved every task on the
first attempt) despite Stage 2 being deliberately designed for difficulty. 案C
(`eval/stage3-difficulty-shape-analysis-20261222.md`) read the 11 real corpus tasks that failed
even in a bare single-shot call (no harness) and found their shape: 6-15+ interacting rules
packed into one function, sometimes a genuine algorithm (not just conditionals) — nothing like
Stage 1/2's 1-3-rule tasks. Stage 3's 10 tasks are built directly from that finding. This file is
written and committed **before** either variant is run, under the same four conditions chappy's
review has required at every stage: stratified evaluation, a blind baseline recorded alongside the
current system, a fixed definition of success recorded before running, no changing the evaluation
criteria after seeing results.

## What changed from Stage 1/2's design, and why
- **Density within one function, not spread across files.** Every task packs 4-7+ rules into a
  single function (cascading suppression, derived/aging priority, coupon stacking with a cap and
  a clamp, cyclic wraparound scheduling, quote-aware parsing, interval merge with containment,
  a length×charset table with a boundary-gated downgrade, FIFO consumption skipping expired lots,
  a dampened reorder threshold, DFS cycle detection distinguishing in-progress from done). 案C
  found this density, not file count, was what the real corpus's hard tasks had in common; Stage
  1/2's multi-file tasks (1-2 rules spread across files) did not reproduce that difficulty.
- **Three tasks are a real algorithm, not a conditional chain**: s-197 (priority sort with a
  derived/aging key), s-201 (interval merge, a classic sweep algorithm), s-205 (DFS cycle
  detection with visiting/done states, not a single visited set). 案C named this explicitly
  (`buildOrder`'s topological sort in the real corpus) as a difficulty axis Stage 1/2 never used.
- **Holdout tests remain strictly derivable from the objective text** (the suite's own standing
  rule since 2026-12-15): every rule a holdout exercises is stated in the objective, with a
  concrete worked example where the rule is non-obvious (cascading suppression, the half-second
  boundary, the wraparound-to-next-week case, etc.). Difficulty comes from needing to implement
  many stated rules correctly at once, not from any undocumented expectation.
- **No "単純な修正" stratum**, continuing Stage 2's rule.
- **No "複数箇所にまたがる修正" stratum this time, deliberately.** 案C's reading of the real
  corpus found file-count was not the actual difficulty driver; Stage 2 already tested 2 such
  tasks and both were solved first-try. Revisiting multi-file difficulty is left to a later stage
  if Stage 3 also undershoots its target.
- **Every task ships a `plausibleWrong`** (10/10) that passes every visible test and fails at
  least one holdout, constructed as a believable *partial* fix of the dense rule set (fixed the
  reported rule, missed an adjacent one; fixed the general case, kept an old special-case path;
  got the right mechanism but the wrong rounding/boundary) — not a hand-wave, each was verified
  by running it through the same dynamic check as the reference.

## Suite
`eval/unseen-stage3-20261222/` — 10 tasks, `s-196`..`s-205`. All ten are newly authored this
session; none reuse or adapt any task from the cumulative 150-task corpus or any other suite in
this repo, including the specific real-corpus tasks 案C read (s-28, s-31, s-36, s-45, s-47, s-56,
s-69, s-72, s-73, s-74, s-83) — Stage 3's tasks are new domains built to the same *shape*, not
copies or light edits of those tasks. Frozen (`SUITE-FREEZE.json`, sha256
`55a0bde1b152e7dcac85539a602f6849def903560b41501cd3f9fb268386a2ae`) and validated both statically
and dynamically (`validate_suite.py --dynamic`, all 10 tasks, all 5 build/test expectations per
task, all passing) before this file was written.

## The two systems compared (same 10 tasks, same model, same machine, sequential)
- **current**: `HarnessKernelPilot` built from this branch's HEAD at run time (includes the
  `examinerCycles` visibility fix, `9218c5d`, and the s-187 reproducibility check, `d132ff1` —
  neither changes any judging/orchestration behavior, both are measurement-only).
- **baseline**: `HarnessKernelPilot` built from commit `2e3079a` — the same baseline commit used
  in Stage 1 and Stage 2, kept identical on purpose so all three stages measure the same "today's
  net effect" scope. Built in a separate `git worktree` under `~/Tools/` (this repo's convention).
- Model: `backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`
  (qwen4-rem5), identical for both runs, same as every stage of this evaluation program.
- `--examiner` on (default), `--scope package` (default), `--gated` not passed (off) — same
  configuration as Stage 1/2.
- Neither run's model is shown `reference`/`holdoutTests`/`plausibleWrong` — only
  `objective`/`initialFiles`/`protectedTests`/`maxEdits`/`maxLines`.
- Single provenance per variant, enforced by `eval/provenance.py`.
- Before either variant runs, a lightweight environment-health check (`vm.swapusage`, top CPU
  consumers) is recorded; if `preTaskHealthGate` blocks a task mid-run, that row is logged as a
  deviation (per the standing evidence-preservation procedure) and retried once the gate passes,
  never silently dropped or treated as a measured result.

## Success definitions (fixed now; not to be redefined after seeing results)
Identical to Stage 1/2's, taken as-is from `eval/b5-runner/kpi.py`:
1. **compile/build success**: the final candidate package builds.
2. **testsPassed**: builds AND the visible acceptance tests all pass.
3. **proxySuccess**: `testsPassed` AND the hidden `holdoutTests` also all pass.
4. **falseSuccess**: `testsPassed` but a holdout test fails.
5. **evidence completeness**: for any task where `examinerCheck.reverified` (or a cycle within
   `examinerCycles`) claims a drop, `eval/examiner-audit-20261219/audit_evidence_completeness.py`
   must report Level 1+2 OK.
6. **single provenance**: confirmed via `eval/provenance.py show <out>`.
Additionally reported, descriptively, not redefining the above: **first-pass rate**
(`modelFirstPass == MODEL_FIRST_PASS_PASS`), the explicit ~75% target this suite is designed
toward, and examiner/repair engagement (`examinerCheck`, `examinerCycles` outcomes). If first-pass
rate lands far from ~75% again, that is reported as a suite-calibration fact, not adjusted
retroactively to look like a hit.

## Stratification (declared now, by task ID — not decided after seeing results)
| Stratum | Task IDs |
|---|---|
| 密度の高い規則の同時実装（案Cの中心的知見） | s-196, s-198, s-200, s-202, s-203, s-204 |
| 本物のアルゴリズム（条件分岐だけではない） | s-197, s-201, s-205 |
| 非対称な例外・カスケードルール | s-196, s-202 |
| reverificationによる誤削除リスク（境界の解釈がexaminer自身の再導出でもぶれうる） | s-199, s-203, s-204 |

(Several task IDs are listed under more than one stratum, same convention as Stage 1/2: the strata
describe shape, not a disjoint partition.)

Results will be reported overall AND broken down by this table, for both variants, side by side.

## What will NOT be done after this point
- No task, holdout test, or stratification mapping in this suite will be edited once a run has
  started against it, for either variant.
- No success-definition field will be redefined after seeing either variant's results.
- The ~75% first-pass target will not be adjusted after seeing results to make the outcome look
  like it hit the target; the actual rate is reported as measured, whatever it is.
- If something forces a deviation (health-gate block, a runner crash, an environment-invalid row),
  the original attempt's row is kept in `results.jsonl` as-is (never deleted/edited) and the
  deviation is logged separately with its reason.
