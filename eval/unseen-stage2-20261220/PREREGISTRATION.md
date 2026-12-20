# Unseen batch Stage 2 — pre-registered methodology (written BEFORE any run)

Stage 1 (`eval/unseen-stage1-20261220/`) tied 10/10 on both variants, but its own RESULTS.md
correction records that the real reason Stage 1 carried no signal was that its tasks were easy
enough for the model's first proposal to pass every visible test immediately — not that the
examiner failed to run (that part of Stage 1's original write-up was a kpi.json instrumentation
gap, fixed separately in commit `6fe8921` before this suite was designed). Stage 2 is built
specifically so that is no longer true: tasks here are chosen to resemble the real 150-task
corpus's difficulty (~75% first-pass rate), not a single clean boundary fix, and several are
built so a plausible first attempt leaves a real defect for the examiner to confirm. This file is
written and committed **before** either variant is run, per the same four conditions chappy's
review attached to progressing to further unseen-batch stages (stratified evaluation, a blind
baseline recorded alongside the current system, a fixed definition of success recorded before
running, no changing the evaluation criteria after seeing results).

## What changed from Stage 1's design, and why
- **No trivial tasks.** Every Stage 1 task was a single, cleanly-stated boundary fix the model
  solved first-try on both variants. None of Stage 2's 10 tasks is that shape: each needs either
  several files touched correctly, a multi-part rule (two independent requirements in one
  objective), a calculation easy to get algebraically "close enough but wrong" (rounding vs.
  ceiling, remainder direction, tie-break comparator), or a convention that contradicts the
  common-sense default (lower number = higher priority, documented only in a comment).
- **Holdout tests still only probe what the objective text states**, per this suite's own
  standing rule (`SUITE-SCHEMA.md`'s 2026-12-15 lessons-learned section) — difficulty comes from
  implementation subtlety and multi-file reach, never from an undocumented hidden requirement.
  Each task's `rationale` field states, in the same spirit as Stage 1, which objective sentence
  each holdout test is traceable to.
- **Every task ships a `plausibleWrong` variant** (10/10, same as Stage 1) that is a genuinely
  plausible partial fix — passes every visible test, fails at least one holdout — constructed to
  resemble a believable half-fix (fixed the file with a visible test, missed the other; fixed the
  reported case, missed an adjacent boundary; fixed the common-sense direction, missed the
  counter-intuitive one). These are a design aid for verifying the suite itself (dynamic
  validation), not something the model sees; the live measurement is whatever the model's actual
  first attempt and the harness's own examiner/repair pipeline do, not assumed to match
  `plausibleWrong`.

## Suite
`eval/unseen-stage2-20261220/` — 10 tasks, `s-186`..`s-195`. All ten are newly authored this
session; none reuse or adapt any task from the cumulative 150-task corpus, Stage 1, or any other
suite in this repo. Frozen (`SUITE-FREEZE.json`, sha256 `033622c2d9c01d80863ce2ef0227114022b763d94e4eb280798b7e00ea958a99`)
and validated both statically and dynamically (`validate_suite.py --dynamic`, all 10 tasks, all 5
build/test expectations per task, all passing) before this file was written.

## The two systems compared (same 10 tasks, same model, same machine, sequential)
- **current**: `HarnessKernelPilot` built from this branch's HEAD at run time — includes today's
  (session 4 + session 5) P0/P1 fixes already measured in Stage 1, plus the Stage 2 instrumentation
  fix (`6fe8921`, makes `examinerCheck`/`examinerExaminations`/etc. visible in kpi.json; a
  measurement-visibility change only, not a behavior change — verified by a live single-task smoke
  re-check before this suite was built, see Stage 1 RESULTS.md's correction section).
- **baseline**: `HarnessKernelPilot` built from commit `2e3079a` — the same baseline commit used in
  Stage 1 (today's session-4 start-of-day HEAD). Kept identical to Stage 1's baseline, deliberately,
  so Stage 2 measures the same "today's net effect" scope Stage 1 defined, now on tasks actually
  likely to exercise it. Built in a separate `git worktree` under `~/Tools/` (matching this repo's
  existing worktree convention — Stage 1 hit a sandbox/path false negative building under
  `/private/tmp/...` and corrected it this same way), never mixed into the main checkout.
- Model: `backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`
  (qwen4-rem5), identical for both runs, same as Stage 1 and the whole evaluation program.
- `--examiner` on (default, matches production), `--scope package` (default), `--gated` **not**
  passed (off) — same configuration as Stage 1. This matters more here than it did in Stage 1: with
  `--gated` off, `TaskOrchestrator`'s `risky` gate is unconditionally true, so the examiner follow-up
  runs on every task that reaches `testsPassed`, not just risk-flagged ones (see Stage 1's
  correction). The instrumentation fix means this run can actually show that happening.
- Neither run's model is shown `reference`/`holdoutTests`/`plausibleWrong` — only
  `objective`/`initialFiles`/`protectedTests`/`maxEdits`/`maxLines`, the same established boundary
  as the whole 150-task corpus and Stage 1.
- Single provenance per variant, enforced mechanically by `eval/provenance.py` (distinct `--out`
  directory per variant).

## Success definitions (fixed now; not to be redefined after seeing results)
Identical to Stage 1's, taken as-is from the existing `eval/b5-runner/kpi.py`:
1. **compile/build success**: the final candidate package builds.
2. **testsPassed**: builds AND the visible acceptance tests (in `initialFiles`) all pass.
3. **proxySuccess**: `testsPassed` AND the hidden `holdoutTests` also all pass when added.
4. **falseSuccess**: `testsPassed` but a holdout test fails.
5. **evidence completeness**: for any task where `examinerCheck.reverified` claims a drop,
   `eval/examiner-audit-20261219/audit_evidence_completeness.py` must report Level 1+2 OK.
6. **single provenance**: confirmed via `eval/provenance.py show <out>` after each run.
`compile success` and `testsPassed`/`proxySuccess` are never conflated in reporting.

## New measurement this stage adds (declared now, not invented after seeing results)
Because of the instrumentation fix, each result row can now additionally report, purely
descriptively (none of this redefines proxySuccess/falseSuccess above):
- **examiner engagement**: whether `examinerCheck` is present and its `outcome`
  (`examinerPassed`, a confirmed-finding outcome, `examinerUnavailable (...)`, etc.).
- **repair engagement**: whether a confirmed Finding reached `BatchExaminerStage.repair()` (visible
  via `examinerCheck`'s repair-stage fields when present) and what it did (adopted / partially
  adopted / declined / rolled back).
- **first-pass rate**: `modelFirstPass == MODEL_FIRST_PASS_PASS` rate, reported per variant and
  overall, specifically because Stage 1 showed this suite dimension needs watching (10/10 on tasks
  meant to be harder would itself be a finding, not assumed away).
These are reported as observed, whatever they turn out to be — including if some tasks still show
no examiner/repair engagement, or if first-pass rate comes in above or below the ~75% target; the
target informed task design, it is not a result to be forced.

## Stratification (declared now, by task ID — not decided after seeing results)
| Stratum (chappy's list, reused from Stage 1) | Task IDs |
|---|---|
| 複数箇所にまたがる修正 (spans multiple files) | s-186, s-191 |
| examinerの診断能力が必要 (needs careful diagnosis) | s-188, s-189, s-190, s-192, s-195 |
| repairの部分採用が必要なケース (partial-adopt relevant) | s-191 |
| 不変条件の独立検証が必要なケース (invariant-friendly domain) | s-193 |
| reverificationによる誤削除リスクがあるケース (correlated-error-prone domain) | s-187, s-194 |

(No "単純な修正" stratum this stage, by design — see "What changed" above. Several task IDs are
listed under more than one stratum, same convention as Stage 1's s-182: the strata describe shape,
not a disjoint partition, and which mechanism actually fires for a given task is the live
measurement, not assumed by this table.)

Results will be reported overall AND broken down by this table, for both variants, side by side.

## What will NOT be done after this point
- No task, holdout test, or stratification mapping in this suite will be edited once a run has
  started against it, for either variant.
- No success-definition field will be redefined after seeing either variant's results.
- The ~75% first-pass target will not be adjusted after seeing results to make the outcome look
  like it hit the target; the actual rate is reported as measured.
- If something forces a deviation (a runner crash, an environment-invalid row, a task that needs
  re-running), the original attempt's row is kept in `results.jsonl` as-is (never deleted/edited)
  and the deviation is logged separately with its reason.
