import Foundation
import HarnessCore
import HarnessExecution

/// Hunk-level partial adoption (split out of BatchExaminerStage+Repair.swift, 2026-12-26, supervisor: a
/// wrong confirmed finding should not block adopting a repair that fixed everything else, even within
/// one file). `filesLikelyRelevant`'s disjoint-files path (BatchExaminerStage+Repair.swift, chappy
/// review 2026-12-20) only ever helps a multi-file task; most of this suite's tasks are one file, where
/// Stage 4 (eval/unseen-stage4-20261222/RESULTS.md「誤った指摘が、隠しテストに通る修理を捨てさせる」)
/// found a repair that passed every hidden test rolled back anyway because 2 of 5 confirmed findings
/// never cleared — the findings were themselves wrong, but nothing live can tell a wrong finding from a
/// real remaining bug without a reference solution. What IS knowable live: whether a SMALLER set of this
/// round's edits still compiles and keeps every previously-passing test (package and examiner) passing.
/// Finding that largest safe subset, and recording whichever confirmed findings it does not resolve as
/// declined (not silently dropped, not silently kept), is what this file does.
extension BatchExaminerStage {
    /// A maximal run of non-context `FileDiffLine`s (removal and/or addition, uninterrupted by a context
    /// line) is one hunk. Returned as index groups into `diffLines`, in file order.
    static func hunkGroups(in diffLines: [FileDiffLine]) -> [[Int]] {
        var groups: [[Int]] = [], current: [Int] = []
        for (index, line) in diffLines.enumerated() {
            if line.kind == .context {
                if !current.isEmpty { groups.append(current); current = [] }
            } else {
                current.append(index)
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups
    }

    /// Reconstructs the file text with only the selected hunks applied: a context line always passes
    /// through; a removal in a selected hunk is dropped (as the proposal intended), in an unselected one
    /// it is kept (the removal never happened); an addition in a selected hunk is kept, in an unselected
    /// one it is dropped. At the extremes this is exact: `selected` = every hunk reconstructs
    /// `proposedContent`; `selected` = none reconstructs `originalContent`.
    static func applyingHunks(_ diffLines: [FileDiffLine], hunks: [[Int]], selected: Set<Int>) -> String {
        var hunkOfLine: [Int: Int] = [:]
        for (hunkIndex, group) in hunks.enumerated() { for line in group { hunkOfLine[line] = hunkIndex } }
        var out: [String] = []
        for (index, line) in diffLines.enumerated() {
            switch line.kind {
            case .context: out.append(line.text)
            case .removal:
                if hunkOfLine[index].map({ !selected.contains($0) }) ?? true { out.append(line.text) }
            case .addition:
                if hunkOfLine[index].map({ selected.contains($0) }) ?? false { out.append(line.text) }
            }
        }
        return out.joined(separator: "\n")
    }

    /// Binary search, bounded to `maxTrials` calls of `passes`, for the largest hunk subset `passes`
    /// confirms. Every subset this returns was itself given to `passes` and accepted directly — never
    /// assembled from two separately-tested halves without one more confirming call — so a caller can
    /// adopt the result without re-checking it. Falls back to the empty subset (never itself tested: the
    /// caller's state before any of these hunks is the precondition for calling this at all, and is safe
    /// by construction) when nothing larger is confirmed within budget. Bounded recursion: a candidate
    /// set over 1 element that fails splits into two halves, each searched the same way.
    static func largestPassingHunkSubset(count: Int, maxTrials: Int,
                                         passes: (Set<Int>) async throws -> Bool) async rethrows -> (subset: Set<Int>, trials: Int) {
        guard count > 0 else { return ([], 0) }
        var trials = 0
        func attempt(_ set: Set<Int>) async throws -> Bool { trials += 1; return try await passes(set) }
        func search(_ set: Set<Int>) async throws -> Set<Int> {
            guard !set.isEmpty, trials < maxTrials else { return [] }
            if try await attempt(set) { return set }
            guard set.count > 1 else { return [] }
            let sorted = set.sorted(), mid = sorted.count / 2
            let keptLeft = try await search(Set(sorted[..<mid]))
            guard trials < maxTrials else { return keptLeft }
            let keptRight = try await search(Set(sorted[mid...]))
            let larger = keptLeft.count >= keptRight.count ? keptLeft : keptRight
            let combined = keptLeft.union(keptRight)
            guard combined != keptLeft, combined != keptRight, trials < maxTrials else { return larger }
            return try await attempt(combined) ? combined : larger
        }
        let best = try await search(Set(0..<count))
        return (best, trials)
    }

    /// Tries to salvage `lastProposals` (the last round `repair()` ran, still on disk) hunk by hunk when
    /// neither the full round nor the file-disjoint path could be kept. `accepted` is the caller's
    /// accumulated proposal list across all of this `repair()` call's rounds; `note` is the caller's own
    /// evidence writer (so this still contributes to the same `examinerCheck`/`repairRounds` record).
    /// Returns the proposals to return from `repair()` on success, or nil to fall through to the
    /// caller's own `rollbackAll()` (nothing salvageable, or only 0-1 hunks to begin with — a single
    /// hunk has nothing to bisect, so it is left to the existing all-or-nothing gate).
    static func adoptHunkSubset(lastProposals: [FileChangeProposal], confirmed: [String], verdicts: [String: String],
                                examples: [String], accepted: [FileChangeProposal], finding: Finding, root: URL,
                                directory: URL, isolated: IsolatedPackageExecution, evidence: URL,
                                budget: inout RequirementCoverage.Budget, record: BatchRunRecord,
                                note: ([String: Any]) throws -> Void, maxHunkTrials: Int = 6) async throws -> [FileChangeProposal]? {
        let perFile = lastProposals.map { (path: $0.relativePath, original: $0.originalContent,
                                           diffLines: $0.diffLines, hunks: hunkGroups(in: $0.diffLines)) }
        let totalHunks = perFile.reduce(0) { $0 + $1.hunks.count }
        guard totalHunks > 1 else { return nil }
        var fileStart: [Int] = []; var cursor = 0
        for file in perFile { fileStart.append(cursor); cursor += file.hunks.count }
        func contents(for selected: Set<Int>) -> [(path: String, text: String)] {
            perFile.enumerated().map { index, file in
                let start = fileStart[index]
                let local = Set(selected.compactMap { $0 >= start && $0 < start + file.hunks.count ? $0 - start : nil })
                return (file.path, applyingHunks(file.diffLines, hunks: file.hunks, selected: local))
            }
        }
        func write(_ selected: Set<Int>) throws {
            for (path, text) in contents(for: selected) {
                try text.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
            }
        }
        var hunkTrial = 0
        let (bestSubset, hunkTrials) = try await largestPassingHunkSubset(count: totalHunks, maxTrials: maxHunkTrials) { selected in
            try write(selected)
            guard try await BatchCompilerRepair.compile(isolated, evidence: evidence, root: root) == nil,
                  case .passed = try await BatchCompilerRepair.test(isolated, evidence: evidence) else { return false }
            hunkTrial += 1
            let recheck = try await runExam(finding.tests, candidate: finding.candidate, root: root, target: finding.target,
                visibleTests: finding.visibleTests, evidence: directory.appendingPathComponent("examiner-hunk-\(hunkTrial)"))
            return brokenExaminerTests(finding.passing, in: recheck).isEmpty
        }
        guard !bestSubset.isEmpty else {
            // Nothing salvageable within budget: put the round back exactly as it was before any of its
            // hunks, so the transaction `rollbackAll()` the caller runs next is a content no-op (its own
            // bookkeeping, not these files, is what actually needs undoing).
            for file in perFile { try? file.original.write(to: root.appendingPathComponent(file.path), atomically: true, encoding: .utf8) }
            return nil
        }
        try write(bestSubset)
        let finalRecheck = try await runExam(finding.tests, candidate: finding.candidate, root: root, target: finding.target,
            visibleTests: finding.visibleTests, evidence: directory.appendingPathComponent("examiner-hunk-final"))
        let declined = confirmed.filter { !SecondCandidate.matches(#"✔ Test (examiner_\w+)\(\) passed"#, in: finalRecheck).contains($0) }
        var finalAccepted = accepted
        finalAccepted.removeAll { candidate in lastProposals.contains { $0.relativePath == candidate.relativePath } }
        for (path, text) in contents(for: bestSubset) {
            guard let original = perFile.first(where: { $0.path == path })?.original, text != original else { continue }
            if let rebuilt = try? FileLineDiff.proposal(
                document: EditableSourceDocument(relativePath: path, content: original), proposedContent: text) {
                finalAccepted.append(rebuilt)
            }
        }
        _ = budget.consume(.examinerRepair)
        record.append("recoveryActions", bestSubset.count == totalHunks ? "examinerRepair" : "examinerRepairHunkPartial")
        try note(["outcome": bestSubset.count == totalHunks ? "applied (all hunks, declined findings unresolved by a wrong finding only)"
                  : "partiallyApplied: \(bestSubset.count) of \(totalHunks) hunks kept, \(totalHunks - bestSubset.count) declined",
                  "confirmed": confirmed, "verdicts": verdicts, "examples": examples, "declinedTests": declined,
                  "hunksKept": bestSubset.count, "hunksTotal": totalHunks, "hunkTrials": hunkTrials,
                  "files": finalAccepted.map(\.relativePath)])
        return finalAccepted
    }
}
