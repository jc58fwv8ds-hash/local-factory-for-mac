#!/usr/bin/env python3
"""Exploratory, not preregistered: were the model's independent derivations behind a confirmed finding really separate answers?

python3 derivations.py --metrics <collect_metrics output> [--metrics ...] <out>/<variant> [...]

A finding is confirmed after the expected value is derived again without showing it, before and after the retest. Prints one JSON line per
finding: the number of derivation calls, and whether the first and last have the same prompt and the same response, byte for byte."""
import argparse, collections, json, re
from pathlib import Path


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--metrics", required=True, action="append", type=Path); ap.add_argument("outs", nargs="+", type=Path)
    a = ap.parse_args()
    metrics = {r["run"]: r for f in a.metrics for r in map(json.loads, f.read_text().splitlines()) if not r.get("summary")}
    for out in a.outs:
        for row in map(json.loads, (out / "results.jsonl").read_text().splitlines()):
            output = Path(row["output"]); findings = metrics[output.name]["findings"]
            if not findings: continue
            calls = collections.defaultdict(list)
            for call in map(json.loads, (output / "model-calls.jsonl").read_text().splitlines()):
                prompt = call["messages"][-1]["content"]
                if "<hidden>" not in prompt: continue
                for test in set(re.findall(r"func (examiner_\w+)\(", prompt)): calls[test].append((prompt, call["response"], call.get("temperature")))
            for x in findings:
                c = calls[x["test"]]
                print(json.dumps({"out": "/".join(out.parts[-2:]), "id": row["id"], "cycle": x["cycle"], "test": x["test"], "verdict": x["verdict"],
                                  "calls": len(c), "temperatures": sorted({t for _, _, t in c}),
                                  "samePrompt": len(c) > 1 and c[0][0] == c[-1][0], "sameResponse": len(c) > 1 and c[0][1] == c[-1][1]}, ensure_ascii=False))


if __name__ == "__main__":
    main()
