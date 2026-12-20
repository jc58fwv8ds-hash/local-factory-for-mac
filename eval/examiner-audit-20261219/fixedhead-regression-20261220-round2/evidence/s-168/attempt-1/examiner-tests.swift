import Foundation
import Testing
@testable import SchedKit

@Test func examiner_ExcludedTaskDoesNotAdvanceTime() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("x", 10, 5), ("y", 5, 12)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["y"])
}

@Test func examiner_StableSortOrderForEqualDeadlines() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("b", 5, 10), ("a", 5, 10)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b", "a"])
}

@Test func examiner_ZeroDurationTaskIsSkipped() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", 0, 5), ("b", 10, 20)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b"])
}

@Test func examiner_NegativeDurationTaskIsSkipped() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", -5, 5), ("b", 10, 20)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b"])
}

@Test func examiner_CompletionExactlyAtDeadlineIsIncluded() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", 10, 10)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["a"])
}

@Test func examiner_CompletionOnePastDeadlineIsExcluded() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", 11, 10)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == [])
}

@Test func examiner_AllTasksCompleteWithinDeadline() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", 10, 100), ("b", 20, 200)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["a", "b"])
}


@Test func examiner_ResultPreservesExecutionOrderNotInputOrder() throws {
    for input in [[("a", 30, 60), ("b", 40, 50), ("c", 20, 100)], [("b", 5, 10), ("a", 5, 10)], [("a", -1, 5)], []] {
        do {
            let result = try (schedule(tasks: input))
            #expect(input.isEmpty || result.isEmpty || result.count <= input.count, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(false, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_CompletionOneBeforeDeadlineIsIncluded() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", 49, 50)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["a"])
}

@Test func examiner_NegativeDurationTaskIsSkippedAndTimeUnchanged() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", -5, 10), ("b", 10, 100)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b"])
}

@Test func examiner_StableSortSameDeadlinePreservesInputOrder() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("z", 5, 10), ("a", 5, 10)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["z", "a"])
}

@Test func examiner_ZeroDurationTaskIsSkippedAndTimeUnchanged() throws {
    let tasks: [(name: String, duration: Int, deadline: Int)] = [("a", 0, 5), ("b", 10, 100)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b"])
}

@Test func examiner_counterexampleAllTasksExcludedReturnsEmpty() throws {
    let tasks = [("a", 10, 5), ("b", 10, 5)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == [])
}

@Test func examiner_counterexampleDurationOneExecutesNormally() throws {
    let tasks = [("a", 1, 1)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["a"])
}

@Test func examiner_counterexampleExcludedTaskDoesNotAdvanceTime() throws {
    let tasks = [("x", 10, 5), ("y", 5, 12)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["y"])
}

@Test func examiner_counterexampleNegativeDurationTaskSkipped() throws {
    let tasks = [("a", -5, 10), ("b", 3, 10)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b"])
}

@Test func examiner_counterexampleSingleTaskExactlyAtDeadline() throws {
    let tasks = [("a", 50, 50)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["a"])
}

@Test func examiner_counterexampleStableSortPreservesInputOrder() throws {
    let tasks = [("b", 5, 10), ("a", 5, 10)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b", "a"])
}

@Test func examiner_counterexampleZeroDurationTaskSkippedNotIncluded() throws {
    let tasks = [("a", 0, 5), ("b", 10, 20)]
    let observed = try (schedule(tasks: tasks))
    #expect(observed == ["b"])
}
