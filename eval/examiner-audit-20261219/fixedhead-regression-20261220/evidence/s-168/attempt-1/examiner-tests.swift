import Foundation
import Testing
@testable import SchedKit









@Test func examiner_counterexampleExactDeadlineIncluded() throws {
    let result = schedule(tasks: [("x", 10, 10)])
    let observed = try (result)
    #expect(observed == ["x"])
}

@Test func examiner_counterexampleSameDeadlinePreservesInputOrder() throws {
    let result = schedule(tasks: [("b", 5, 10), ("a", 5, 10)])
    let observed = try (result)
    #expect(observed == ["b", "a"])
}

