# Unseen batch Stage 1 — pre-registered methodology (written BEFORE any run)

chappy's 7th review (`~/chappy-review-1646-full.md`, (c)/(d)4-6) authorized progressing to Stage 1
(10 unseen tasks) only under four conditions: stratified evaluation, a blind baseline recorded
alongside the current system, a fixed definition of success recorded before running, and no
changing the evaluation criteria after seeing results. This file is written and committed
**before** either variant is run, specifically so there is a record to check against afterward.

## Suite
`eval/unseen-stage1-20261220/` — 10 tasks, `s-176`..`s-185`. All ten are newly authored this
session; none reuse or adapt any existing task from the cumulative 150-task corpus or any other
suite in this repo. Frozen (`SUITE-FREEZE.json`) and validated both statically and dynamically
(`validate_suite.py --dynamic`, all 10 tasks, all 5 build/test expectations per task) before this
file was written.

## The two systems compared (same 10 tasks, same model, same machine, sequential — not concurrent,
rem5/llama-server allows one in-flight request)
- **current**: `HarnessKernelPilot` built from this branch's HEAD at the time of the run.
- **baseline**: `HarnessKernelPilot` built from commit `2e3079a` — the HEAD at the start of
  today's session (session 4), i.e. immediately before `e29e944` (the actual s-171 diagnosis-
  truncation fix) and everything committed today. Built in a separate `git worktree`, never
  mixed into the main checkout. This isolates **today's** net effect, not the whole multi-day
  improvement program — a deliberate, narrower scope, stated here rather than implied.
- Model: `backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`
  (qwen4-rem5), the standing model for this whole evaluation program, identical for both runs.
- `--examiner` on (default, matches production), `--scope package` (default). Neither run's model
  is shown `reference`/`holdoutTests`/`plausibleWrong` — `SuiteTaskRunner` only ever exposes
  `objective`/`initialFiles`/`protectedTests`/`maxEdits`/`maxLines` to the model, the same
  established boundary used for the whole 150-task corpus; this was not re-verified from scratch
  this session, since changing it is out of scope for a Stage 1 run.
- Single provenance per variant, enforced mechanically by `eval/provenance.py` (distinct `--out`
  directory per variant; it refuses to mix rows measured under different model/commit/binary/suite
  conditions into one `results.jsonl`).

## Success definitions (fixed now; not to be redefined after seeing results)
Taken as-is from the existing `eval/b5-runner/kpi.py` (already used for the whole 150-task corpus,
not invented for this run):
1. **compile/build success**: the final candidate package builds.
2. **testsPassed**: builds AND the visible acceptance tests (in `initialFiles`) all pass.
3. **proxySuccess**: `testsPassed` AND the hidden `holdoutTests` also all pass when added — the
   actual "did it implement the real intent" measure, not just "did it satisfy the shown tests."
4. **falseSuccess**: `testsPassed` but a holdout test fails — the visible tests were satisfied by
   code that does not actually implement the request (every task here has a `plausibleWrong`
   variant exercising exactly this).
5. **evidence completeness** (separate axis, not folded into proxySuccess): for any task where
   `examinerCheck.reverified` claims a drop, `eval/examiner-audit-20261219/audit_evidence_completeness.py`
   must report Level 1+2 OK.
6. **single provenance**: confirmed via `eval/provenance.py show <out>` after each run — one
   condition set per `--out` directory, no mixed rows.
`compile success` and `testsPassed`/`proxySuccess` are never conflated in reporting: a task can
build and still not count as a real success.

## Stratification (declared now, by task ID — not decided after seeing results)
| Stratum (chappy's list) | Task IDs |
|---|---|
| 単純な修正 (simple fix) | s-176, s-177, s-185 |
| 複数箇所にまたがる修正 (spans multiple files) | s-178, s-179, s-182 |
| examinerの診断能力が必要 (needs careful diagnosis) | s-180, s-181 |
| repairの部分採用が必要なケース (partial-adopt relevant) | s-182 |
| 不変条件の独立検証が必要なケース (invariant-friendly domain) | s-183 |
| reverificationによる誤削除リスクがあるケース (correlated-error-prone domain) | s-184 |

(s-182 is listed under two strata — it is the multi-file task specifically *shaped* for the
partial-adopt mechanism, i.e. two independent, unrelated bugs in two files, one trivial and one
needing a separate constraint remembered. Whether the live examiner/repair pipeline actually
confirms one, both, or neither, and whether a resolve/decline split occurs, is the live
measurement — not assumed by this design, the same honesty standard as the Alpha/Gamma work
earlier this session.)

Results will be reported overall AND broken down by this table, for both variants, side by side.

## What will NOT be done after this point
- No task, holdout test, or stratification mapping in this suite will be edited once a run has
  started against it, for either variant.
- No success-definition field (compile/testsPassed/proxySuccess/falseSuccess/evidence/provenance)
  will be redefined after seeing either variant's results.
- If something forces a deviation (a runner crash, an environment-invalid row, a task that needs
  re-running), the original attempt's row is kept in `results.jsonl` as-is (never deleted/edited)
  and the deviation is logged separately with its reason, per the standing evidence-preservation
  procedure — not silently re-run until it looks better.
