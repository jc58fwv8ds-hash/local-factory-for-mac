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


def contains(haystack, needle):
    return norm(needle) in norm(haystack)


def grade(task, diagnosis):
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
        valid = bool(content) and contains(content, cite.get("quote", ""))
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

    passed = (all(c["hit"] for c in concepts)
              and all(r["satisfied"] for r in required)
              and all(r["hit"] for r in ruled)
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
