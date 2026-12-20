# Evidence-completeness guard, Level 3 (2026-12-20, session 5)

**Ask (chappy review `~/chappy-review-1646-full.md`, priority 1):** Level 1 (file exists,
commit `47f2e19`) and Level 2 (content actually backs up the claim, commit `684b552`) both only
ever inspect whatever is on disk at AUDIT time. Neither proves a file was not edited between when
it was written and when it was later audited or hashed — the standing manifest scripts
(`fixedhead-regression-20261220*/evidence_manifest.py`) make this concrete: they run as a
*separate* pass, after curation, so there is a real window during which a silent edit would go
undetected. Chappy's four-point Level 3 spec: (1) hash immediately at generation, (2) record it
into a manifest, (3) fix the manifest itself with its own hash, (4) bind each entry to its
generation source, generation time, git HEAD, and the executing binary.

## What was built

`eval/evidence_manifest_level3.py` (top-level, not nested in one round's folder — chappy: "この
後の全評価に影響する", meant to be reused by every future round, not rewritten per-folder like the
existing Level 1/2 manifest scripts were):

- `generate(evidence_dir, source_note)`: walks a freshly-curated `evidence/` directory, computes
  each file's SHA-256 *at that moment* (meant to run as part of curation itself — right after
  files are copied in, before the raw `work/` they came from is deleted — not as a later pass),
  and writes `manifest_level3.json` with per-file `sha256`/`sizeBytes`/`generatedAt`/`sourceNote`
  plus manifest-level `head` (`git rev-parse HEAD`) and `executingBinarySha256` (the built
  `HarnessKernelPilot` binary's own hash, generalizing the one-off "バイナリSHA-256" line from the
  `3a4bb9d` regression report into every manifest instead of one commit message). It then hashes
  the manifest file it just wrote and records that in a second file, `manifest_level3.json.sha256`
  — the manifest fixing itself.
- `verify(evidence_dir)`: checks the manifest's own hash FIRST (if the manifest itself was edited,
  nothing it lists can be trusted, so this is reported distinctly and first); then recomputes every
  listed file's current hash against its generation-time hash, and separately flags files present
  on disk but absent from the manifest (added after generation) or listed but missing from disk.

## Validation (synthetic, not committed as fixtures — same convention as the Level 2 commit
`684b552`, which also ran its 8 synthetic cases ephemerally rather than committing them)

Five cases run this session, all matching the expected outcome:
1. Clean generate → verify: `OK`, all files match.
2. One evidence file edited after generation, manifest untouched: `TAMPERED OR INCOMPLETE`,
   names the exact file and both hashes.
3. The matching manifest *row* silently rewritten to agree with the tampered file (what an editor
   touching both the file and the manifest, but not re-deriving `manifest_level3.json.sha256`,
   would produce): caught by the manifest-hash check *first*, reported as `TAMPERED MANIFEST`,
   distinct from case 2 — this is the layer Level 2 and the existing one-shot manifest scripts have
   no equivalent of.
4. A new file added to the evidence directory after generation: flagged as "never in the
   generation-time manifest."
5. A manifested file deleted: flagged as "missing from disk."

Also confirmed inside this repo (not just in a scratch dir) that `head` correctly resolves to the
real `git rev-parse HEAD` and `executingBinarySha256` correctly finds and hashes the built
`HarnessKernelPilot` binary when one exists at either known build path.

## Honest limit (chappy's own standard — do not claim more than what was measured)

This catches ACCIDENTAL or PARTIAL tampering: an evidence file edited without also updating the
manifest and its hash file (case 2), or a manifest row edited without also re-deriving
`manifest_level3.json.sha256` (case 3). It is not a cryptographic signature and cannot stop someone
with write access to the whole evidence directory from deliberately rewriting all three
consistently (file, manifest row, and the manifest's hash file) in one pass — that needs external
signing or append-only storage outside this repo, which is out of scope here. It also cannot
retroactively prove anything about evidence that already existed before this tool did: it was not
run against the real `fixedhead-regression-20261220*` evidence already committed, because hashing
that NOW would only be Level 1/2-equivalent (whatever is currently on disk), not a true
generation-time guarantee — claiming otherwise would overstate what was actually measured. The
standing procedure (生データ保持→ホワイトリスト収集→Level1+2監査→ハッシュ一覧→集計確認→削除) should
have this `generate()` call inserted between curation and the Level 1+2 audit, starting with the
next real batch run, not applied after the fact to past rounds.
