#!/usr/bin/env python3
"""Exploratory, not preregistered: does an adopted repair break inputs that were right before it?

DEVELOPER_DIR=<Xcode> python3 repair_inputs.py <work directory> <out>/<variant> [...]

The hidden tests bundle several inputs into one test, so a repair that breaks one input of a test that already failed is not a
regression in metric 7. This compares the code with the reference input by input, on generated inputs (s-206 and s-211: every short
combination of the meaningful characters; s-210: totals from 1 to 10^18). Prints one JSON line per adopted repair
(`broken`: right before, wrong after) and one per final code that passed the visible tests. The inputs are artificial, so the counts are
not a rate of failure in use. The packages run outside the sandbox: read the generated code first."""
import itertools, json, random, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

TASKS = Path(__file__).resolve().parent.parent / "tasks"
ADOPTED = ("applied", "partiallyApplied")
MAIN = {
    "s-206": r'''import Foundation
setvbuf(stdout, nil, _IOLBF, 0)
while let line = readLine() {
    let q = QueryParser().parse(line)
    print("\(q.required)|\(q.excluded)|\(q.tags)")
}''',
    "s-210": r'''let n = CommandLine.arguments.dropFirst().map { Int($0)! }
print(CostAllocator().allocate(total: n[0], weights: Array(n.dropFirst())))''',
    "s-211": r'''import Foundation
setvbuf(stdout, nil, _IOLBF, 0)
let names: [Character: String] = ["a": "a", "n": "\n", "r": "\r", "e": "😀"]
while let line = readLine() {
    let text = line.map { names[$0]! }.joined()
    print((-1...text.utf16.count + 1).map { offset -> String in
        let p = PositionMapper().position(in: text, utf16Offset: offset)
        return "\(p.line):\(p.column)"
    }.joined(separator: " "))
}'''}
rng = random.Random(4)


def combinations(tokens, longest): return ["".join(t) for n in range(1, longest + 1) for t in itertools.product(tokens, repeat=n)]


INPUTS = {
    "s-206": combinations(["a", " ", "-", '"', "tag:"], 6),
    "s-211": combinations("anre", 5),
    "s-210": [(t, w) for e in range(1, 19) for t in (10**e, 5 * 10**e if e < 18 else 10**18, rng.randrange(1, 10**e))
              for w in ([1, 1], [3, 3, 1], [1_000_000], [500_000, 300_000, 200_000], [0, 1, 1])]}


def answers(tid, sources, work):
    """What the code answers for every input of the task."""
    task = json.loads((TASKS / f"{tid}.json").read_text())
    sources = {**{p: t for p, t in task["initialFiles"].items() if p.startswith("Sources/")}, **sources, "main.swift": MAIN[tid]}
    work.mkdir(parents=True, exist_ok=True)
    for path, text in sources.items(): (work / Path(path).name).write_text(text, encoding="utf-8")
    subprocess.run(["swiftc", *(str(work / Path(p).name) for p in sources), "-o", str(work / "run")], check=True, capture_output=True)
    if tid != "s-210":
        found = []
        while len(found) < len(INPUTS[tid]):  # the code stopped on an input: record it and go on with the next
            text = "\n".join(INPUTS[tid][len(found):]) + "\n"
            p = subprocess.run([work / "run"], input=text, capture_output=True, text=True, timeout=300)
            found += p.stdout.splitlines() + (["crash"] if p.returncode else [])
        return found

    def one(value):  # one process per input: an overflow stops the process
        try: p = subprocess.run([work / "run", *map(str, [value[0], *value[1]])], capture_output=True, text=True, timeout=10)
        except subprocess.TimeoutExpired: return "timeout"
        return p.stdout.strip() if p.returncode == 0 else "crash"
    with ThreadPoolExecutor(4) as pool: return list(pool.map(one, INPUTS[tid]))


def main():
    work, reference = Path(sys.argv[1]), {}
    for out in map(Path, sys.argv[2:]):
        for row in map(json.loads, (out / "results.jsonl").read_text().splitlines()):
            tid, output, root = row["id"], Path(row["output"]), Path(row["root"])
            if tid not in MAIN or not row.get("testsPassed"): continue
            if tid not in reference: reference[tid] = answers(tid, json.loads((TASKS / f"{tid}.json").read_text())["reference"], work / f"reference-{tid}")
            right, inputs, head = reference[tid], INPUTS[tid], {"out": "/".join(out.parts[-2:]), "id": tid}
            cycles = [c for c in json.loads((output / "result.json").read_text()).get("examinerCycles") or [] if c["outcome"].startswith(ADOPTED)]
            final = {str(p.relative_to(root)): p.read_text() for p in root.glob("Sources/**/*.swift")}

            def before(cycle):
                f = next(output.rglob("examiner-repair-prerepair" + ("" if cycle == 1 else f"-c{cycle}") + ".json"), None)
                return json.loads(f.read_text()) if f else None

            def examples(indices, **columns):
                return [{"input": inputs[i], **{k: v[i] for k, v in columns.items()}, "reference": right[i]} for i in indices[:3]]

            last = answers(tid, final, work / f"{output.name}-final")
            wrong = [i for i in range(len(right)) if last[i] != right[i]]
            print(json.dumps({**head, "final": True, "proxySuccess": bool(row.get("proxySuccess")), "adoptedRepairs": len(cycles), "inputs": len(right),
                              "wrong": len(wrong), "examples": examples(wrong, final=last)}, ensure_ascii=False), flush=True)
            for cycle in (c["cycle"] for c in cycles):
                old = answers(tid, before(cycle), work / f"{output.name}-{cycle}-before")
                later = before(cycle + 1)
                new = answers(tid, later, work / f"{output.name}-{cycle}-after") if later else last
                assert len(old) == len(new) == len(right) == len(inputs)
                broken = [i for i in range(len(right)) if old[i] == right[i] != new[i]]
                print(json.dumps({**head, "cycle": cycle, "inputs": len(right), "wrongBefore": sum(a != b for a, b in zip(old, right)),
                                  "wrongAfter": sum(a != b for a, b in zip(new, right)), "fixed": sum(o != r == n for o, r, n in zip(old, right, new)),
                                  "broken": len(broken), "examples": examples(broken, before=old, after=new)}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
