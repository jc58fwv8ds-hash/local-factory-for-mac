import Foundation
import Testing
@testable import TaskOrchestrator

struct LowRiskSamplingTests {
    @Test func zeroRateOrEmptyIDNeverSamples() {
        #expect(!LowRiskSampling.included(taskID: "s-166", rate: 0))
        #expect(!LowRiskSampling.included(taskID: "", rate: 0.5))
    }

    @Test func sameIDAndRateAlwaysAgreeAcrossCalls() {
        let ids = (1...50).map { "s-\($0)" }
        let first = ids.map { LowRiskSampling.included(taskID: $0, rate: 0.3) }
        let second = ids.map { LowRiskSampling.included(taskID: $0, rate: 0.3) }
        #expect(first == second)
    }

    @Test func aHigherRateIncludesEverythingALowerRateDoes() {
        let ids = (1...200).map { "s-\($0)" }
        let low = Set(ids.filter { LowRiskSampling.included(taskID: $0, rate: 0.1) })
        let high = Set(ids.filter { LowRiskSampling.included(taskID: $0, rate: 0.4) })
        #expect(low.isSubset(of: high))
    }

    @Test func rateOneIncludesEveryNonEmptyID() {
        #expect((1...30).allSatisfy { LowRiskSampling.included(taskID: "s-\($0)", rate: 1) })
    }

    @Test func roughlyMatchesTheRequestedRateOverManyIDs() {
        let ids = (1...2_000).map { "task-\($0)" }
        let included = ids.filter { LowRiskSampling.included(taskID: $0, rate: 0.1) }.count
        #expect(abs(Double(included) / Double(ids.count) - 0.1) < 0.03)
    }
}
