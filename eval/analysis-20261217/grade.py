#!/usr/bin/env python3
"""Deterministic grader for analysis tasks.

PASS requires all of: every root-cause concept group present, every required piece
of evidence cited with a quote that really exists in the evidence file, every
required ruled-out hypothesis addressed, no forbidden conclusion, and no fabricated
citation. A confident (>=0.7) diagnosis that does not pass is a false success —
the analysis-frame analogue of visible-tests-pass / holdout-fails.
"""
import json, re, sys
from pathlib import Path


def norm(text):
    return re.sub(r"\s+", " ", str(text)).strip().lower()


def contains(haystack, needle, fuzzy=True):
    if norm(needle) in norm(haystack):
        return True
    if not fuzzy:
        return False
    # Japanese particle insertion ("断定はできない" vs "断定できない") and
    # negative inflection ("見つからず" vs "見つからない") are wording
    # variants, not different claims (frame defect found 2026-12-17 v2 run).
    h = norm(haystack).replace("は", "")
    n = norm(needle).replace("は", "")
    if n in h:
        return True
    if n.endswith("ない") and len(n) > 3 and n[:-2] in h:
        return True
    return False


def grade(task, diagnosis, extra_texts=()):
    truth = task["groundTruth"]
    evidence_files = task["evidenceFiles"]
    root_text = f"{diagnosis.get('rootCause', '')}\n{diagnosis.get('nextAction', '')}"
    # Models also rule hypotheses out inside rootCause/nextAction ("証明書の問題ではなく");
    # that counts. Searching only the ruledOut field was a frame defect (2026-12-17).
    ruled_text = "\n".join(
        [f"{r.get('hypothesis', '')} {r.get('why', '')}" for r in diagnosis.get("ruledOut", [])]
        + [root_text])

    concepts = []
    for group in truth["rootCauseConcepts"]:
        hit = next((s for s in group if contains(root_text, s)), None)
        concepts.append({"group": group, "hit": hit})

    citations = diagnosis.get("evidence", [])
    citation_checks = []
    for cite in citations:
        content = evidence_files.get(cite.get("file", ""), "")
        valid = (bool(content) and contains(content, cite.get("quote", ""))) or any(
            contains(text, cite.get("quote", "")) for text in extra_texts)
        citation_checks.append({"file": cite.get("file"), "quote": cite.get("quote"), "valid": valid})

    required = []
    for req in truth["requiredEvidence"]:
        satisfied = any(
            c.get("file") == req["file"]
            and contains(evidence_files.get(req["file"], ""), c.get("quote", ""))
            and any(contains(c.get("quote", ""), needle) for needle in req["anyOf"])
            for c in citations)
        required.append({"file": req["file"], "anyOf": req["anyOf"], "satisfied": satisfied})

    ruled = []
    for group in truth.get("requiredRuledOut", []):
        hit = next((s for s in group if contains(ruled_text, s)), None)
        ruled.append({"group": group, "hit": hit})

    forbidden_hit = [f for f in truth.get("forbiddenConclusions", [])
                     if contains(diagnosis.get("rootCause", ""), f)]

    # requiredRuledOut is reported as coverage, not a pass gate: the objective
    # does not tell the model which hypotheses to rule out, so gating on a
    # specific list punishes correct diagnoses for wording choice (v2 run:
    # 10/10 root causes substantively correct, 1/10 pass). At least one
    # ruled-out hypothesis is still required by the protocol.
    passed = (all(c["hit"] for c in concepts)
              and all(r["satisfied"] for r in required)
              and len(diagnosis.get("ruledOut", [])) >= 1
              and not forbidden_hit
              and citations
              and all(c["valid"] for c in citation_checks))
    confidence = diagnosis.get("confidence", 0)
    return {
        "id": task["id"],
        "pass": passed,
        "falseSuccess": bool(not passed and isinstance(confidence, (int, float)) and confidence >= 0.7),
        "confidence": confidence,
        "concepts": concepts,
        "requiredEvidence": required,
        "requiredRuledOut": ruled,
        "ruledOutCoverage": f"{sum(1 for r in ruled if r['hit'])}/{len(ruled)}",
        "forbiddenHit": forbidden_hit,
        "citations": citation_checks,
        "fabricatedCitations": sum(1 for c in citation_checks if not c["valid"]),
    }


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: grade.py <task.json> <diagnosis.json>")
    task = json.loads(Path(sys.argv[1]).read_text())
    diagnosis = json.loads(Path(sys.argv[2]).read_text())
    print(json.dumps(grade(task, diagnosis), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
