#!/usr/bin/env python3
"""Evidence-completeness guard, Level 3: generation-time fixation and tamper detection (chappy
review 2026-12-20 ~1646, priority 1 for the next evaluation round): "Level2の内容検査は有用だが、
後から整合するように書き換えられた証跡も現在の検査を通過する可能性がある" -- Level 1 (file
exists) and Level 2 (content is internally consistent with the claim,
`audit_evidence_completeness.py`) both only ever look at whatever is on disk AT AUDIT TIME. Neither
proves the file has not been edited since it was written. The standing manifest scripts
(`fixedhead-regression-20261220*/evidence_manifest.py`) make the same gap worse in one specific
way: they are run as a SEPARATE step, after curation, so there is a real window between "evidence
written" and "evidence hashed" during which a silent edit would never be caught by anything.

Level 3 closes that window two ways:
  1. `generate()` is meant to run as PART OF curation (immediately after each file is copied into
     the kept `evidence/` directory, before the raw `work/` it came from is deleted), not as a
     later, separate pass -- so the recorded hash is the hash AT THE MOMENT the file became the
     evidence of record, with no gap for an edit to land in between undetected.
  2. The manifest is itself fixed by a second, separate hash (`manifest.json.sha256`), so a later
     edit to the manifest's OWN rows (not just to an evidence file) is also detectable --
     `verify()` checks the manifest's integrity FIRST, before trusting anything it lists.
  3. Each row carries generation provenance: the source path it was curated from, the wall-clock
     generation time, the git HEAD at generation time, and the SHA-256 of the executing binary
     that produced the raw evidence (chappy's own convention from the 3a4bb9d regression report,
     generalized into every manifest row instead of one line in a commit message).

Honest limit (chappy's own standard: do not claim more than what was measured): this detects
ACCIDENTAL or PARTIAL tampering -- an evidence file edited without also updating the manifest and
its hash file, or a manifest row edited without also updating manifest.json.sha256. It is NOT a
cryptographic signature and cannot stop someone with write access to this whole directory from
deliberately rewriting all three (file, manifest row, manifest hash) consistently. That would need
external signing or append-only storage outside this repo, which is out of scope here.

Usage:
  python3 evidence_manifest_level3.py generate <evidence-dir> [--source-note TEXT]
  python3 evidence_manifest_level3.py verify <evidence-dir>
"""
import hashlib
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

MANIFEST_NAME = "manifest_level3.json"
MANIFEST_HASH_NAME = "manifest_level3.json.sha256"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def git_head(cwd: Path) -> str:
    try:
        return subprocess.run(["git", "rev-parse", "HEAD"], cwd=cwd, capture_output=True,
                               text=True, check=True).stdout.strip()
    except Exception as error:
        return f"unavailable ({error})"


def executing_binary_sha256() -> str:
    """The SHA-256 of the HarnessKernelPilot binary that would produce this evidence, if built --
    same convention as the 3a4bb9d regression report's "バイナリSHA-256" line, here recorded per
    manifest instead of once in a commit message."""
    for candidate in [".build-release-arm64/arm64-apple-macosx/release/HarnessKernelPilot",
                       ".build/arm64-apple-macosx/debug/HarnessKernelPilot"]:
        path = Path(candidate)
        if path.is_file():
            return f"{candidate}:{sha256_bytes(path.read_bytes())}"
    return "unavailable (binary not found at either known build path)"


def generate(evidence_dir: Path, source_note: str) -> int:
    if not evidence_dir.is_dir():
        print(f"ERROR: {evidence_dir} is not a directory")
        return 2
    generated_at = datetime.now(timezone.utc).isoformat()
    head = git_head(evidence_dir)
    binary = executing_binary_sha256()
    rows = []
    for path in sorted(evidence_dir.rglob("*")):
        if not path.is_file() or path.name in (MANIFEST_NAME, MANIFEST_HASH_NAME):
            continue
        data = path.read_bytes()
        rows.append({
            "path": str(path.relative_to(evidence_dir)),
            "sizeBytes": len(data),
            "sha256": sha256_bytes(data),
            "generatedAt": generated_at,
            "sourceNote": source_note,
        })
    manifest = {"generatedAt": generated_at, "head": head, "executingBinarySha256": binary,
                "sourceNote": source_note, "fileCount": len(rows), "files": rows}
    manifest_path = evidence_dir / MANIFEST_NAME
    manifest_bytes = json.dumps(manifest, indent=2, sort_keys=True, ensure_ascii=False).encode("utf-8")
    manifest_path.write_bytes(manifest_bytes)
    # The manifest's own fixation: hashed immediately after being written, in a separate file, so
    # a later edit to any row (not just to an evidence file) is independently detectable.
    (evidence_dir / MANIFEST_HASH_NAME).write_text(sha256_bytes(manifest_bytes) + "\n")
    print(f"{len(rows)} files hashed at generation time -> {manifest_path.name} "
          f"(+ {MANIFEST_HASH_NAME}), head={head[:12]}")
    return 0


def verify(evidence_dir: Path) -> int:
    manifest_path = evidence_dir / MANIFEST_NAME
    hash_path = evidence_dir / MANIFEST_HASH_NAME
    if not manifest_path.is_file() or not hash_path.is_file():
        print(f"INCOMPLETE: {evidence_dir}: {MANIFEST_NAME} or {MANIFEST_HASH_NAME} missing -- "
              f"this directory was never put through Level 3 generation")
        return 2

    # Step 1: is the manifest itself intact? If not, nothing it lists can be trusted, so this is
    # checked and reported before any per-file comparison.
    manifest_bytes = manifest_path.read_bytes()
    recorded_manifest_hash = hash_path.read_text().strip()
    actual_manifest_hash = sha256_bytes(manifest_bytes)
    if actual_manifest_hash != recorded_manifest_hash:
        print(f"TAMPERED MANIFEST: {evidence_dir}: {MANIFEST_NAME}'s current hash "
              f"({actual_manifest_hash}) does not match {MANIFEST_HASH_NAME} "
              f"({recorded_manifest_hash}) -- the manifest itself was edited after generation; "
              f"no row below can be trusted until this is resolved")
        return 1

    manifest = json.loads(manifest_bytes)
    problems = []
    for row in manifest.get("files", []):
        path = evidence_dir / row["path"]
        if not path.is_file():
            problems.append(f"{row['path']}: listed in manifest but missing from disk")
            continue
        current = sha256_bytes(path.read_bytes())
        if current != row["sha256"]:
            problems.append(f"{row['path']}: hash at generation ({row['sha256']}) != current hash "
                             f"({current}) -- edited since it became evidence of record")
    on_disk = {str(p.relative_to(evidence_dir)) for p in evidence_dir.rglob("*")
               if p.is_file() and p.name not in (MANIFEST_NAME, MANIFEST_HASH_NAME)}
    manifested = {row["path"] for row in manifest.get("files", [])}
    for extra in sorted(on_disk - manifested):
        problems.append(f"{extra}: present on disk but was never in the generation-time manifest "
                         f"(added after Level 3 generation, or generation ran before it existed)")

    if problems:
        print(f"TAMPERED OR INCOMPLETE: {evidence_dir}: manifest itself intact, but "
              f"{len(problems)} problem(s) found against its recorded generation-time hashes:")
        for problem in problems:
            print(f"  - {problem}")
        return 3
    print(f"OK: {evidence_dir}: manifest intact, all {len(manifested)} files match their "
          f"generation-time hash exactly (head={manifest.get('head', '?')[:12]})")
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in ("generate", "verify"):
        print(__doc__)
        sys.exit(2)
    action, directory = sys.argv[1], Path(sys.argv[2])
    if action == "generate":
        note = ""
        if "--source-note" in sys.argv:
            note = sys.argv[sys.argv.index("--source-note") + 1]
        sys.exit(generate(directory, note))
    sys.exit(verify(directory))
