# Partial repair adoption, normal-path integration attempt, 2026-12-20

**Purpose (chappy review 2026-12-20 07:32 (c)/(d)3, adopted 2026-12-20 14:06):** the existing
partial-adoption confirmation (`PartialRepairLiveFireScenario`, commit 25cf9d6) calls
`BatchExaminerStage.repair()` directly with a hand-built `Finding` — `confirmed`/`verdicts`/
`entries` are all typed in by this project, so none of the real confirmation pipeline
(reverse-verification, crash isolation, blind recompute, the 2026-12-20 invariant independent
check) runs before `repair()` ever sees it. `PartialRepairNormalPathScenario`
(`Sources/TaskOrchestrator/PartialRepairNormalPathScenario.swift`, CLI:
`HarnessKernelPilot --partial-repair-normalpath <candidate> <model> <outputRoot>`) moves the
boundary one real stage earlier: the two-bug package and the examiner's test SOURCE are still
fixed (for reproducibility — getting the examiner's own test-generation to discover two
unrelated bugs in one pass is non-deterministic, per the live-fire scenario's own doc comment),
but the `Finding` handed to `repair()` now comes from a live call to
`BatchExaminerStage.confirmFindings` — the same function `examine()` calls in production —
instead of being constructed by hand.

## Result (`outcome.json`, one live run against rem5/Qwen4)

`confirmFindings` only confirmed `examiner_alphaDoubleCase` (`code_wrong`, blind recompute
agreed: expected 10, observed 6). `examiner_betaMysteryCase` — the deliberately
impossible-for-any-fix assertion `#expect(betaMystery(5) == betaMystery(5) + 1)`, reused
unchanged from `PartialRepairLiveFireScenario` (reflexivity makes it unsatisfiable by
construction, independent of what the model writes) — was dropped by `reverifyExpectations`
BEFORE `repair()` ever ran: `"examiner_betaMysteryCase": "written observed + 1; independently
derived 5"`. Only one test reached `repair()`, so `repairRan: false` — the partial-adoption
branch specifically (two confirmed tests, one resolved and one still failing in a disjoint
file) was not exercised this attempt.

**This is not a failure of the fix or the harness; it is the real pipeline behaving correctly.**
Reverification's entire purpose is to drop a literal that independent derivation does not agree
with. `observed + 1` is self-referential — it names no fixed value the spec implies, so nothing
can "independently derive" it either, and a blind rederivation from the spec alone produces `5`
(the actual code's output), which disagrees. The self-referential-impossible-literal trick that
makes Beta un-fixable BY CONSTRUCTION in the hand-fed live-fire scenario is, by that same
construction, indistinguishable from a wrong expectation to reverification — so running the real
confirm pipeline on this exact Beta shape structurally cannot hand `repair()` a confirmed,
un-fixable-by-construction second bug. A genuinely un-fixable-but-independently-derivable second
bug (a real, hard defect rather than a reflexivity trick) would need a non-trivial function,
which was out of scope to design and verify live within this session.

## What this attempt DID establish, for the first time

A `Finding` assembled by the real `confirmFindings` (live reverse-verification + blind recompute,
not hand-typed `confirmed`/`verdicts`) was handed to `repair()`, and `repair()` correctly
resolved the one real confirmed bug (Alpha) end to end. Previously this boundary was never
crossed live — `PartialRepairLiveFireScenario` fabricates the Finding entirely. The
partial-adoption branch itself (`BatchExaminerStage.swift`'s `filesLikelyRelevant`-gated kept/
declined split) remains verified only by: (a) `BatchExaminerRepairPartialAdoptionTests.swift`'s
pure offline unit tests of `filesLikelyRelevant`, and (b) the hand-fed live-fire scenario. Full
normal-path coverage of the partial-adoption branch specifically — confirm() independently
producing two confirmed, file-disjoint findings where one resolves and one does not — remains
open; flagging as future work rather than re-attempting further live cycles this session (each
cycle unavoidably costs several minutes of live inference and risks the same reverification
interaction recurring by the same construction).

## Not mixed into the cumulative 150-task count or the batch15 regression

This is a synthetic two-file scenario (`PartialKit`), not a suite task; it was never intended to
be, and is not.

DONE
