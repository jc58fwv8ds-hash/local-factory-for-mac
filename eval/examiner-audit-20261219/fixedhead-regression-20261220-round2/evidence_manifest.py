#!/usr/bin/env python3
"""Evidence-preservation manifest, generated BEFORE the raw work/ directory is deleted (standing
procedure fixed 2026-12-20, chappy review 14:06 "削除前の完全性検査を手順として固定": raw data is
kept until curation + the completeness check + this hash manifest all pass, in that order, before
anything is deleted). Lists every file under evidence/ with its size and SHA-256, computed from
disk while the raw work/ output this was curated from still exists, so a mismatch would be caught
before it becomes unrecoverable -- unlike fixedhead-regression-20261220's evidence_manifest.py
(written after that round's accidental deletion, so it could only hash git blobs after the fact),
this one is disk-based and has no recovery to verify.

python3 evidence_manifest.py
"""
import hashlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
EVIDENCE = HERE / "evidence"


def main():
    rows = []
    for path in sorted(EVIDENCE.rglob("*")):
        if not path.is_file():
            continue
        data = path.read_bytes()
        rows.append({
            "path": str(path.relative_to(HERE)),
            "size_bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })
    out = HERE / "evidence_manifest.tsv"
    with out.open("w") as f:
        f.write("path\tsize_bytes\tsha256\n")
        for r in rows:
            f.write(f"{r['path']}\t{r['size_bytes']}\t{r['sha256']}\n")
    print(f"{len(rows)} files listed -> {out}")


if __name__ == "__main__":
    main()
