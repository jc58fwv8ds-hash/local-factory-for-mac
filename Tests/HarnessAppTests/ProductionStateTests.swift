import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// State visibility (GUI redesign, state first): running vs. waiting-for-decision
/// is derived from existing store state, never tracked separately.
struct ProductionStateTests {
    func item(_ title: String, _ status: WorkStatus) -> WorkItem {
        WorkItem(title: title, detail: "", status: status)
    }

    @Test func generatingOrRunningChangeIsWorking() {
        let items = [item("a", .completed), item("b", .active), item("c", .pending)]
        let generating = ProductionState.derive(isGenerating: true, runningChanges: 0, readyChanges: 0,
                                                approvalWaiting: false, needsAttentionItems: 0, workItems: items)
        #expect(generating.phase == .working)
        #expect(generating.completedItems == 1 && generating.totalItems == 3)
        #expect(generating.activeItemTitle == "b")
        let running = ProductionState.derive(isGenerating: false, runningChanges: 1, readyChanges: 2,
                                             approvalWaiting: true, needsAttentionItems: 0, workItems: items)
        #expect(running.phase == .working) // running wins; the queue is still there when it stops
    }

    @Test func readyApprovalAndAttentionCountAsWaitingForDecision() {
        let state = ProductionState.derive(isGenerating: false, runningChanges: 0, readyChanges: 1,
                                           approvalWaiting: true, needsAttentionItems: 1, workItems: [])
        #expect(state.phase == .waitingForDecision(3))
        #expect(state.totalItems == 0 && state.activeItemTitle == nil)
    }

    @Test func nothingRunningOrWaitingIsIdle() {
        let state = ProductionState.derive(isGenerating: false, runningChanges: 0, readyChanges: 0,
                                           approvalWaiting: false, needsAttentionItems: 0,
                                           workItems: [item("a", .completed)])
        #expect(state.phase == .idle && state.completedItems == 1 && state.totalItems == 1)
    }
}
