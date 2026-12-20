# s-171 diagnosis-truncation fix — deterministic live reproduction (2026-12-20, session 5)

**Why:** chappy's 7th review (`~/chappy-review-1646-full.md`, (d)2 / final instruction 2) explicitly
rejected waiting for the production 700-token budget to happen to truncate a diagnosis by chance —
two full production batch runs this same day never reached `repair()` with s-171 at all, so the
fix (commit `e29e944`: `ExaminerRepairDiagnosis.needsRetry` fires on a missing RECHECK; `isUsable`
discards a diagnosis still missing 2+ fields after one bounded re-ask) had only ever been confirmed
against canned, hand-typed cut-off strings (75/75 unit tests). Chappy asked for a test that controls
the token budget and the resulting truncation directly, live, instead of waiting.

## What changed in production code

`BatchExaminerStage.repair()`'s inline diagnosis block (ask → parse → one bounded same-budget
retry → discard if still unusable) is pulled out, unchanged in behavior, into
`BatchExaminerStage.diagnoseOnce(objective:feedbackHead:previousAttempts:map:model:outputTokens:)`
(`Sources/TaskOrchestrator/BatchExaminerStage+Repair.swift`). `repair()` calls it with the same
fixed `outputTokens: 700` as before — no production behavior change. The only reason to extract it
is so a test can drive the real function directly with an artificially tiny budget, instead of
needing a copy of the logic or hoping the production budget gets cut off by chance.

## The live test

`Tests/TaskOrchestratorTests/DiagnosisTruncationLiveTests.swift` (`HARNESS_PIPELINE_TESTS=1`) asks
a real question built to need a long, step-by-step answer (a 4-stage unit conversion —
meters→yards→feet→inches→millimeters — the same "trace it step by step" shape as s-171's own
arithmetic re-trace) under `outputTokens: 40`, far too small for any reasonable answer to finish.
Two live runs (this session) both confirmed truncation deterministically: the raw first answer
genuinely missed RECHECK (and often LOCATION), `ExaminerRepairDiagnosis.needsRetry` correctly said
yes both times, and the real `diagnoseOnce` retried with the same budget, exactly reproducing
s-171's actual trigger condition on demand rather than by chance.

## A new, narrower finding (not s-171 itself, found live by this test)

Run 1's retry recovered all four field LABELS this time (`isUsable` only checks label presence),
but the RECHECK field's own VALUE was itself cut off mid-computation
(`` `convertChain(100.0)` → 100.0 × 1.0936133 = 1 ``, missing the remaining ×3×12×25.4 steps and
landing on a visibly wrong number) — see `outcome-run1-truncation-not-usable.json`. Because all
four labels were present, `isUsable`'s field-count gate does not discard it, so this diagnosis
would be forwarded to the builder with a wrong RECHECK line, which s-171's original failure
(2+ labels missing outright) never exercised. Run 2 (the version committed with this test) did not
reproduce the bad-content case on that particular call — live model output varies — so this is
reported as a real, observed, bounded risk rather than asserted as a deterministic test outcome
(doing so would make the test flake across reruns on ordinary model variance).

**Why this is bounded, not escalated to a fix today:** the diagnosis text is advisory context
appended to the builder's prompt (`fixFeedback`), not the ground truth driving acceptance — the
real measured finding (`expression`/`expected`/`observed`, from `ExaminerRepairDiagnosis.Entry`)
reaches the builder unaffected either way, and every round is still gated on the real compile/test/
recheck outcome regardless of how good the stated diagnosis was. A wrong RECHECK line can mislead
reasoning but cannot by itself fabricate a false PASS. Robustly detecting "this field's value looks
cut off mid-sentence" (vs. a short-but-complete answer) is a real design question — not a one-line
patch — so it is left as an open item rather than rushed.

## Test suite
`swift test` (no filter): 617 tests, 6 issues — the same two known-unrelated pre-existing failures
every prior session has recorded (`MissingResourceCheckTests`, `SigningRenewalGuardTests`), no new
regressions. `swift test --filter TaskOrchestratorTests`: all passing.
