# Partial repair adoption, normal-path integration — second pass (2026-12-20, session 5)

**Why a second pass:** chappy's 7th review (`~/chappy-review-1646-full.md`, question (b)) judged the
first `PartialRepairNormalPathScenario` attempt (`f972b5a`, README in the sibling
`partial-repair-normalpath-20261220/` directory) as progress but not the thing actually asked for.
That attempt's Beta (`#expect(observed == observed + 1)`, reused unchanged from
`PartialRepairLiveFireScenario`) is unsatisfiable by construction, so `reverifyExpectations` always
drops it before `repair()` ever runs — it proved the `confirmFindings → repair()` wire works, but
never put more than one confirmed test in front of `repair()`, so the partial-adoption branch itself
(`BatchExaminerStage+Repair.swift`'s `resolvedTests`/`lastStillFailing` disjoint-files check) was
never exercised. Chappy's 7-point requirement for this test: (1) several genuinely fixable findings,
(2) all pass `confirmFindings`, (3) only some become repairable, (4) `repair()` receives multiple,
(5) adopt/decline splits as expected, (6) the final artifact reflects only the adopted fix, (7) the
declined fix is not mixed in.

**Design change (`Sources/TaskOrchestrator/PartialRepairNormalPathScenario.swift`):** Beta is
replaced by Gamma, a second bug chosen to be independently derivable and non-self-referential (so
`reverifyExpectations` has no construction-level reason to drop it), in its own file inside the same
`permitted` edit scope as Alpha. The scope matters mechanically, not just thematically:
`filesLikelyRelevant` (the disjoint-files safety check) builds its `candidateFiles` only from
`files` (the permitted production sources) — a defect in a file excluded from `permitted` would
never register as "still failing in file X" and the disjoint-files gate could never fire for it at
all. Gamma has to be a real, permitted, fixable-in-principle bug for the partial-adopt branch to be
reachable in the first place.

## Two live attempts against rem5/Qwen4 (`backburner:rem5:...Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`)

Both attempts: `confirmFindings` confirmed BOTH tests (real reverse-verification + blind recompute,
not assumed), so both reached `repair()` together — the thing the first attempt never achieved.
Both times, `repair()` resolved BOTH tests in round 1 (`outcome: "applied round 1"`), with a
correct causal diagnosis and correct final code for both files. Neither attempt exercised the
partial-adoption branch itself (nothing to resolve vs. decline — everything resolved).

- **Attempt 1** (`outcome-attempt1-gammaRound.json`): Gamma = `gammaRound`, truncating integer
  division (`x / 3`) instead of round-to-nearest. The builder's own stated diagnosis correctly named
  rounding vs. truncation for both files and fixed both correctly
  (`alphaDouble: x * 2`; `gammaRound: Int((Double(x) / 3.0).rounded())`).
- **Attempt 2** (`outcome-attempt2-gammaRank.json`): Gamma = `gammaRank(names, scores)`, a two-key
  sort (score descending, name ascending tie-break) where the buggy stub returns the input
  unchanged. Chosen because a primary-key-only fix is a realistic mistake shape for this input
  (`["c","b","a"], [3,5,5]` — a naive stable sort by score alone would leave the tied `b`/`a` in
  their original, wrong relative order). The builder's diagnosis explicitly reasoned through the
  tie-break ("sort by score desc then name asc") before writing code, and the final code is a
  correct, general two-key sort — not a special-cased fix for this one input.

**Honest reading:** this is real, incremental progress — two genuinely different real findings now
flow from `confirmFindings` into `repair()` together and both get correctly diagnosed and fixed,
which the first attempt never achieved. It is not what chappy's (b) asked for: the adopt/decline
split itself remains unobserved via the real pipeline after two attempts with two different bug
shapes. The structured diagnosis step (CAUSE/LOCATION/FIX_PLAN/RECHECK, chappy 2026-12-18) appears
to be working well for well-specified, fairly-derivable bugs across multiple files in one round —
which is itself worth reporting, but it also means constructing a bug that is simultaneously (a)
fair (independently derivable, not self-referential, so it survives `reverifyExpectations`) and (b)
reliably unresolved by this model within 3 rounds is close to adversarial against what the
diagnosis step was built to do well. No further live attempts were made this session rather than
keep spending rem5 calls chasing a split that may simply be rare now; this is left as an open item
for the next session rather than forced.

## Not touched
`PartialRepairLiveFireScenario` (the original hand-built-Finding test, commit `25cf9d6`) is kept
unchanged as the unit-level supplementary test chappy said to preserve, not delete.
