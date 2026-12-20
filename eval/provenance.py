#!/usr/bin/env python3
"""Which model, candidate commit, harness build and options produced the rows in <out>/results.jsonl, so that
rows measured under different conditions are never silently averaged together (used by eval/b5-runner/run_suite.py
and kpi.py). `python3 provenance.py show <out>` prints the distinct condition sets found in an existing <out>."""
import hashlib, json, subprocess, sys
from pathlib import Path

class MixedConditions(Exception):
    pass

def _git(candidate, *args):
    try:
        return subprocess.run(["git", "-C", candidate, *args], capture_output=True, text=True, timeout=10).stdout.strip()
    except OSError:
        return ""

def _candidate_commit(candidate):
    commit = _git(candidate, "rev-parse", "HEAD") or "no-git"
    dirty = bool(_git(candidate, "status", "--porcelain"))
    return f"{commit}+dirty" if dirty else commit

def _executable_build(executable):
    p = Path(executable)
    try:
        st = p.stat()
        return {"path": str(p), "mtime": st.st_mtime, "bytes": st.st_size,
                "sha256": hashlib.sha256(p.read_bytes()).hexdigest()}
    except OSError:
        return {"path": str(p), "mtime": None, "bytes": None, "sha256": None}

def _fingerprint(cond):
    return hashlib.sha256(json.dumps(cond, sort_keys=True).encode()).hexdigest()[:16]

def _suite_freeze_sha256(suite):
    freeze = Path(suite) / "SUITE-FREEZE.json"
    return hashlib.sha256(freeze.read_bytes()).hexdigest() if freeze.exists() else None

def conditions(model, endpoint, candidate, suite, options, executable=None):
    """The full, human-readable description of what will produce the next measured rows."""
    cond = {
        "model": model,
        "endpoint": endpoint,
        "candidateCommit": _candidate_commit(candidate),
        "suite": Path(suite).name,
        "suiteFreezeSha256": _suite_freeze_sha256(suite),
        "options": options,
    }
    if executable is not None:
        cond["harnessBuild"] = _executable_build(executable)
    return cond

def _existing_conditions(out):
    """{fingerprint: full conditions dict} for every distinct condition set already stamped in <out>/results.jsonl."""
    results = Path(out) / "results.jsonl"
    if not results.exists():
        return {}
    found = {}
    for line in results.read_text().splitlines():
        if not line.strip():
            continue
        provenance = (json.loads(line).get("provenance") or {})
        fp, full = provenance.get("conditions"), provenance.get("full")
        if fp and full is not None and fp not in found:
            found[fp] = full
    return found

def begin(out, cond, executable=None, allow_mixed=False, existing_rows=0):
    """The mark to pass to stamp() for every row of this run. Raises MixedConditions if <out> already holds rows
    measured under different conditions than `cond`, unless allow_mixed (existing rows are never rewritten;
    they just keep their own original conditions)."""
    full = dict(cond)
    if executable is not None and "harnessBuild" not in full:
        full["harnessBuild"] = _executable_build(executable)
    fp = _fingerprint(full)
    if existing_rows and not allow_mixed:
        existing = _existing_conditions(out)
        mismatched = {other_fp: other for other_fp, other in existing.items() if other_fp != fp}
        if mismatched:
            lines = [f"this run: {fp} {json.dumps(full, sort_keys=True)}"]
            lines += [f"existing: {other_fp} {json.dumps(other, sort_keys=True)}" for other_fp, other in mismatched.items()]
            raise MixedConditions("\n".join(lines))
    return {"conditions": fp, "full": full}

def stamp(kpi, mark):
    kpi["provenance"] = mark

def _show(out):
    existing = _existing_conditions(out)
    if not existing:
        print(f"no stamped rows in {out}")
        return
    for fp, full in sorted(existing.items()):
        print(f"{fp}: {json.dumps(full, indent=2, sort_keys=True)}")

if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "show":
        _show(sys.argv[2])
    else:
        sys.exit(f"usage: {sys.argv[0]} show <out>")
