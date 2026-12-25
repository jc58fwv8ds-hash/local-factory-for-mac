import Foundation
import Testing
@testable import HarnessCore
@testable import TaskOrchestrator

/// Hunk-level partial adoption (supervisor, 2026-12-26: within one file, a wrong confirmed finding
/// should not block adopting the hunks that fixed everything else). Pure and offline throughout —
/// `largestPassingHunkSubset`'s `passes` closure is a fake here, never a real compile/test/examiner
/// run — unlike wiring it into `repair()` itself, which needs a live run to exercise end to end.
struct BatchExaminerHunkRepairTests {
    // original:           proposed:
    // line 1 (context)    line 1 (context)
    // line 2 (removed)    line 2' (added)        <- hunk 0
    // line 3 (context)    line 3 (context)
    // line 4 (removed)    line 4' (added)        <- hunk 1
    // line 5 (context)    line 5 (context)
    func twoHunkDiff() -> [FileDiffLine] {
        [
            .init(kind: .context, oldLineNumber: 1, newLineNumber: 1, text: "line 1"),
            .init(kind: .removal, oldLineNumber: 2, newLineNumber: nil, text: "line 2"),
            .init(kind: .addition, oldLineNumber: nil, newLineNumber: 2, text: "line 2'"),
            .init(kind: .context, oldLineNumber: 3, newLineNumber: 3, text: "line 3"),
            .init(kind: .removal, oldLineNumber: 4, newLineNumber: nil, text: "line 4"),
            .init(kind: .addition, oldLineNumber: nil, newLineNumber: 4, text: "line 4'"),
            .init(kind: .context, oldLineNumber: 5, newLineNumber: 5, text: "line 5"),
        ]
    }

    @Test func twoHunksAreFoundSeparately() {
        let hunks = BatchExaminerStage.hunkGroups(in: twoHunkDiff())
        #expect(hunks.count == 2)
        #expect(hunks[0] == [1, 2])
        #expect(hunks[1] == [4, 5])
    }

    @Test func aSingleUninterruptedRunIsOneHunkEvenWithRemovalsAndAdditionsMixed() {
        let diff: [FileDiffLine] = [
            .init(kind: .context, oldLineNumber: 1, newLineNumber: 1, text: "a"),
            .init(kind: .removal, oldLineNumber: 2, newLineNumber: nil, text: "b"),
            .init(kind: .removal, oldLineNumber: 3, newLineNumber: nil, text: "c"),
            .init(kind: .addition, oldLineNumber: nil, newLineNumber: 2, text: "b'"),
            .init(kind: .context, oldLineNumber: 4, newLineNumber: 3, text: "d"),
        ]
        #expect(BatchExaminerStage.hunkGroups(in: diff) == [[1, 2, 3]])
    }

    @Test func applyingEveryHunkReconstructsTheProposedContentExactly() {
        let diff = twoHunkDiff()
        let hunks = BatchExaminerStage.hunkGroups(in: diff)
        #expect(BatchExaminerStage.applyingHunks(diff, hunks: hunks, selected: Set(0..<hunks.count))
            == "line 1\nline 2'\nline 3\nline 4'\nline 5")
    }

    @Test func applyingNoHunkReconstructsTheOriginalContentExactly() {
        let diff = twoHunkDiff()
        let hunks = BatchExaminerStage.hunkGroups(in: diff)
        #expect(BatchExaminerStage.applyingHunks(diff, hunks: hunks, selected: []) == "line 1\nline 2\nline 3\nline 4\nline 5")
    }

    @Test func applyingOnlyOneHunkKeepsTheOtherLineAsItWasBefore() {
        let diff = twoHunkDiff()
        let hunks = BatchExaminerStage.hunkGroups(in: diff)
        #expect(BatchExaminerStage.applyingHunks(diff, hunks: hunks, selected: [0]) == "line 1\nline 2'\nline 3\nline 4\nline 5")
        #expect(BatchExaminerStage.applyingHunks(diff, hunks: hunks, selected: [1]) == "line 1\nline 2\nline 3\nline 4'\nline 5")
    }

    // --- largestPassingHunkSubset: a fake `passes` stands in for compile+tests+examiner recheck. ---

    @Test func theFullSetIsReturnedImmediatelyWhenItAlreadyPasses() async {
        // The exact Stage 4 shape (eval/unseen-stage4-20261222/RESULTS.md, rep3 s-206): every hunk
        // together already keeps everything safe (the repair fixed the real bug); only some of the
        // confirmed findings being unresolved is a separate, later decision — never a reason to
        // retry removing hunks that are already known to be jointly safe.
        let (subset, trials) = await BatchExaminerStage.largestPassingHunkSubset(count: 5, maxTrials: 10) { _ in true }
        #expect(subset == Set(0..<5))
        #expect(trials == 1)
    }

    @Test func aSingleBadHunkIsExcludedAndTheRestAreKept() async {
        // Hunk 2 is the only one that breaks something; every subset without it is safe.
        let (subset, trials) = await BatchExaminerStage.largestPassingHunkSubset(count: 4, maxTrials: 10) { set in
            !set.contains(2)
        }
        #expect(subset == [0, 1, 3])
        #expect(trials <= 10)
    }

    @Test func fallsBackToEmptyWhenNoLargerSubsetIsEverConfirmed() async {
        // Every non-empty subset breaks something (two hunks that are each individually fine still
        // conflict in every combination) — the search must not guess; it returns empty, the one
        // subset the caller never needs to test because it is the state before any hunk at all.
        let (subset, trials) = await BatchExaminerStage.largestPassingHunkSubset(count: 3, maxTrials: 20) { set in
            set.isEmpty
        }
        #expect(subset.isEmpty)
        #expect(trials <= 20)
    }

    @Test func everyReturnedNonEmptySubsetWasActuallyGivenToPasses() async {
        // The search must never hand back a union of two separately-tested halves without
        // confirming the union itself — guard this by having `passes` reject any union it was not
        // itself asked about, recording every set it was asked about along the way.
        var asked: [Set<Int>] = []
        let (subset, _) = await BatchExaminerStage.largestPassingHunkSubset(count: 6, maxTrials: 30) { set in
            asked.append(set)
            return set == [0, 1] || set == [3, 4, 5]   // two safe, disjoint, non-adjacent groups
        }
        #expect(asked.contains(subset))
    }

    @Test func respectsTheTrialBudgetAndNeverCallsPassesMoreThanMaxTrials() async {
        var calls = 0
        _ = await BatchExaminerStage.largestPassingHunkSubset(count: 8, maxTrials: 3) { _ in calls += 1; return false }
        #expect(calls <= 3)
    }

    @Test func zeroHunksNeedsNoTrialAtAll() async {
        var calls = 0
        let (subset, trials) = await BatchExaminerStage.largestPassingHunkSubset(count: 0, maxTrials: 5) { _ in calls += 1; return true }
        #expect(subset.isEmpty && trials == 0 && calls == 0)
    }
}
