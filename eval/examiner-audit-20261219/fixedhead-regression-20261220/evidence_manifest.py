#!/usr/bin/env python3
"""Evidence-preservation manifest (chappy review 2026-12-20 14:06, priority 1): the README's
"Correction" section named which 73 files were recovered from unreachable git blobs after the
curation accident, but listed no per-file git blob id / size / SHA-256, so the recovery's integrity
could not be re-checked by anyone other than the session that did it. This script lists every file
currently committed under evidence/ with its git blob SHA-1 (from the tree actually committed, i.e.
what git itself hashed) and an independently computed SHA-256 of the working-tree bytes, so a third
party can confirm the committed blob and the bytes on disk agree without re-deriving anything.

python3 evidence_manifest.py [<commit>]   # default: HEAD
"""
import hashlib
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent.parent  # repo root
EVIDENCE = HERE / "evidence"


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=True).stdout


def main():
    commit = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
    rel_root = EVIDENCE.relative_to(ROOT).as_posix()
    tree = git("ls-tree", "-r", commit, "--", rel_root)
    rows = []
    for line in tree.splitlines():
        meta, path = line.split("\t")
        _mode, _type, blob_sha1 = meta.split()
        full = ROOT / path
        data = full.read_bytes()
        rows.append({
            "path": path,
            "git_blob_sha1": blob_sha1,
            "size_bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })
    rows.sort(key=lambda r: r["path"])
    out = HERE / "evidence_manifest.tsv"
    with out.open("w") as f:
        f.write("path\tgit_blob_sha1\tsize_bytes\tsha256\n")
        for r in rows:
            f.write(f"{r['path']}\t{r['git_blob_sha1']}\t{r['size_bytes']}\t{r['sha256']}\n")
    print(f"{len(rows)} files listed, commit {commit} -> {out}")


if __name__ == "__main__":
    main()
