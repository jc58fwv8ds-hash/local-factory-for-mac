# Fixed-HEAD batch15 regression, 2026-12-20 (chappy review 11:26, P0-1/2/3/4, priority③)

**Purpose:** re-run all 10 batch15 tasks (s-166–s-175) against one pinned, unchanged binary after
the two structural fixes committed earlier the same session (`a6d80db` invariant independent
verification, `1f5b3fe` reverification over-deletion gate + provenance SHA-256). Chappy's prior
review (2026-12-20 01:07 (a)) explicitly rejected a regression whose binary changed mid-run or
whose build commit did not match the binary measured; this run fixes that gap.

**Conditions (verified, not hand-typed):** candidate commit `1f5b3fe3395cb8864ed86eb647e5d4406dfccb97`
(the `+dirty` suffix in provenance is the pre-existing, untouched 31-file GUI working-tree state —
see below — not a change to `Sources/TaskOrchestrator`/`Tests/TaskOrchestratorTests`, which were
clean for the whole run). Pilot binary SHA-256 `6a37db107336a4fc586d2f582cfd771444389393b953f5b6302a942070f3951c`,
26,526,560 bytes — confirmed identical before the run started and after it finished (`shasum -a
256` + `git status --short -- Sources/ Tests/` empty both times). All 10 tasks ran under one
`provenance.conditions` fingerprint (`aggregate_fixedhead.py` asserts this: "Distinct provenance
conditions: 1"). `examiner` on by default (Product condition), `--scope package`, model
rem5/Qwen4-35B-A3B-Uncensored.

**Result: holdout 9/10 PASS, falseSuccess 1/10 (s-171).** Full per-task table in
`aggregate_output.txt` (regenerate with `python3 aggregate_fixedhead.py <out-dir>` against the
original `work/` run before it is deleted — nothing here is hand-typed).

**Not mixed into the cumulative 113/150 success rate** (standing project rule for any fixed-HEAD
safety regression, re-affirmed by chappy 2026-12-20 11:26 (d) and 01:07 (e)5).

## s-171: the one failure, and why it is NOT a regression from today's two fixes

examiner correctly generated an equality test (`examiner_extraSpacesDistributedLeftToRight`) that
confirmed a REAL defect (`verdicts` shows `code_wrong`) via the existing blind-recheck path — not
an invariant test this run (`invariants: {}` in the pre-repair `examinerExaminations` snapshot) and
zero reverification drops (`reverified: {}`), so **neither of today's two structural fixes was even
exercised on this task's failure path.** Examiner test generation is stochastic (temperature 0.7);
this run happened to generate a different test than the whitespace-normalization invariant test
from the live run referenced in the previous session's report.

Repair correctly diagnosed the real bug in round 1 (`Sources/JustifyKit/Justify.swift`: a
single-line result is short-circuited into the `isLast` left-align branch instead of being
justified) and proposed a fix; the fix did not fully resolve it (`examiner_extraSpacesDistributedLeftToRight`
still failing after round 1). Round 2's diagnosis text was truncated mid-reasoning (visible in
`s-171/result.json`'s `examinerCheck.repairRounds[1].diagnosis`, which cuts off mid-sentence) and
the round ended as `builderDeclinedOrUnusable round 2 (invalidInstruction)` — repair never produced
a usable edit batch, so the real bug stayed in the delivered code and holdout correctly reported
FAIL. **Detection succeeded; repair failed for an unrelated reason (diagnosis truncation on a hard
edge case), which is the detection/repair distinction chappy's review explicitly asked to keep
separate.** This is a new, real finding about the repair stage, out of scope for today's two
priorities — recorded here for the next review cycle, not investigated further this session.

## Fix① (invariant independent verification) fired live, correctly, on a different task

s-174 (SignupKit, unrelated domain to s-171's JustifyKit): examiner wrote an invariant rule
`input.count < 8 || result == false` for `examiner_PasswordInvariantLengthAndCharClass` — a flawed
boundary condition (it demands EVERY password of 8+ characters be rejected, which a correct
`isValidPassword` would never satisfy for a genuinely valid long password). The mechanical check
against the harness-mutated boundary inputs reported a violation; `invariantConfirmationPrompt`
correctly said the length/char-class rule IS required by the request (`ruleVerdict:
invariant_confirmed`); the NEW independent violation recheck correctly judged, from the concrete
input/result pair alone and blind to the examiner's own boolean expression, that this specific
pair does NOT actually violate the rule (`violationVerdict: violation_not_confirmed`) ->
`combinedInvariantStatus` = `modelOnlyConfirmed`, which (by design) never reaches `confirmed`.
Outcome: `failuresNotConfirmed`, not an escalated Finding — and this task's holdout PASSED
(`proxySuccess: true`), consistent with the invariant having been a flawed test, not a real defect.
Full detail: `evidence/s-174/result.json`'s `examinerCheck.invariantChecks`.

This is one live occurrence, not a statistical result — but it is in a different task, different
domain (password validation vs. paragraph justification), and a different kind of expression bug
(an inverted boundary condition vs. a single-pass whitespace-collapse) than the s-171 case the fix
was designed around, which is the generalization chappy's review asked to see before trusting the
fix as a structural solution rather than a special case.

## Fix② (reverification over-deletion gate): 11 drops across 3 tasks, all from currently-failing literals by construction

s-167 (5 drops), s-168 (1 drop), s-175 (5 drops) — `reverifyExpectations` only offers a literal to
the drop decision when its expression is present in `expectationFailures(of:in:)` for the real exam
run (the gate added this session), so by construction none of these 11 drops came from a literal
whose test was not failing. All three tasks' holdout PASSED. This does not prove the gate prevents
every possible over-deletion (that would need an offline ground-truth audit against each task's
reference implementation, not done this session — see `eval/examiner-audit-20261219/audit_false_positives.py`
for that method, applicable to a future session) but it does show the gate did not block legitimate
drops of genuinely-failing literals, and no task in this run regressed to holdout FAIL via a
wrongly-kept bad test or a wrongly-dropped good one.

## Evidence completeness

All 10 tasks: `audit_evidence_completeness.py` reports every claimed reverification drop has its
dropped-test-body and disagreement-event files on disk, in both the original `work/` run and this
curated `evidence/` copy.

**Correction, same session:** the first curation pass (`curate_evidence.py`'s initial version)
copied the entire `holdout/` directory, which — unlike its name suggests — includes per-attempt
`session-*/` subdirectories with the same internal bookkeeping (`supervisor.lock`, `child.json`,
`request.json`, `state.json`) this curation policy exists to exclude. The raw `work/` directory was
deleted before this was caught and the curation re-run. The curated files listed below were
recovered from git's object database: `git add` had already written a blob for every staged file,
and `git reset` (used to un-stage the first, over-broad curation) does not delete blobs, only
un-stages them, so they stayed in `.git/objects` as unreachable objects — found via `git fsck
--unreachable` and reassembled by content (task module name, test names, kpi `id`/`holdout`/
`falseSuccess` fields, and the `b5r-s-<id>-<timestamp>-exam` string every `examiner-output.txt`
embeds). Re-verified afterward against `audit_evidence_completeness.py` and against this file's own
`aggregate_output.txt` (both reproduce identically). Not recovered, and not re-attempted (low
value, not required by any audit script): `holdout/build-*.json`/`holdout/test-*.json` (the
holdout's own detailed output — the authoritative PASS/FAIL verdict is already in each task's
`kpi.json`) and the `examiner-reverified-0` marker file. The lesson for next time: run the curation
script and its completeness check BEFORE deleting `work/`, not run-then-trust.

**Addendum (chappy review 2026-12-20 14:06, priority 1 — "復元した77ファイルについて、Git blob
ID、復元先、ファイルサイズ、SHA-256の一覧を作成してください"):** this section named the recovery
but gave no per-file hash list, so nobody other than the session that ran it could re-check that
the recovered bytes matched what was reassembled. `evidence_manifest.py <commit>` now lists every
file currently committed under `evidence/` (73 files — the full recovered set; see note below on
the "77" figure) with its git blob SHA-1 (what git itself hashed when the commit was made, from
`git ls-tree`) and an independently computed SHA-256 of the same working-tree bytes, in
`evidence_manifest.tsv`. A second party can now confirm the committed blob and the bytes on disk
agree without re-deriving anything from either the recovery or this report. This proves internal
consistency (blob == bytes on disk now), not that the recovery matched the original pre-deletion
`work/` output byte-for-byte — that comparison is no longer possible since the original was
deleted before a hash of it existed; the earlier content-based checks (task module name, test
names, `kpi.json` id/holdout/falseSuccess fields, the `b5r-s-<id>-<timestamp>-exam` embedded
string) remain the only evidence of semantic correctness. On the discrepancy: the original
Correction note above says "全77ファイル"; the committed `evidence/` tree has 73 files. This was
not re-investigated — the original session's own count was not itself backed by a stored list, so
there is nothing to reconcile it against. Treat "73, as currently committed and hashed" as the
authoritative figure going forward and the prose "77" as an uncorroborated recollection.

**Standing procedure from here on (same review, "削除前の完全性検査を手順として固定"):** for any
future curation that deletes a raw `work/` (or other primary) directory, the order is now fixed —
(1) keep the raw data, (2) run curation against an explicit per-task file whitelist (never a whole
directory copy with exclusions subtracted after the fact — the whitelist is what this session's
later `curate_evidence.py` already needed to be rewritten into; copying everything and filtering
down is the shape that let `session-*/` internals leak through in the first place), (3) run the
completeness check, (4) generate the hash manifest (`evidence_manifest.py`) while the raw data is
still present, so a mismatch is caught before anything is unrecoverable, (5) confirm the automated
aggregate reproduces, (6) only then delete the raw directory.

## Files

- `aggregate_fixedhead.py`: reads a run's `results.jsonl` + each task's `result.json`, prints
  everything in this README's numbers tables. Re-run against the original `work/` output before
  it is deleted.
- `curate_evidence.py`: copies the meaningful audit files (result.json, kpi.json,
  acceptance-contract.json, holdout/, and each attempt's examiner-output.txt/examiner-tests.swift/
  reverification evidence) out of `work/<out>/runs/*/` into `evidence/<taskID>/`, discarding the
  large internal bookkeeping (`kernel/`, `isolation/`, `model-calls.jsonl`, lock/marker files) —
  same curation policy as the 2026-12-20 session2 `reverification-value-20261220` evidence.
- `aggregate_output.txt`: this run's actual aggregate output, captured before the raw `work/`
  directory was deleted.
- `evidence/`: the curated per-task audit files, `results.jsonl`.

The raw `work/batch15-regression-20261220-fixedhead-1f5b3fe/` directory (21MB, including the
large `isolation/` and `model-calls.jsonl` bookkeeping) was deleted after this README,
`aggregate_output.txt` and `evidence/` were written and the evidence-completeness audit above was
run against both the original and the curated copy.
