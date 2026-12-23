import HarnessCore

/// What is running and what waits for the user's decision, derived from the store's
/// existing state only (GUI redesign handover, 2026-12-12: state visibility first).
/// No new bookkeeping: if a source state changes, this follows it.
struct ProductionState: Equatable {
    enum Phase: Equatable {
        /// Something is being made now.
        case working
        /// Nothing runs; N items wait for the user's decision.
        case waitingForDecision(Int)
        /// Nothing runs and nothing waits.
        case idle
    }

    var phase: Phase
    var completedItems: Int
    var totalItems: Int
    var activeItemTitle: String?

    static func derive(isGenerating: Bool, runningChanges: Int, readyChanges: Int,
                       approvalWaiting: Bool, needsAttentionItems: Int,
                       workItems: [WorkItem]) -> ProductionState {
        let waiting = readyChanges + (approvalWaiting ? 1 : 0) + needsAttentionItems
        let phase: Phase = (isGenerating || runningChanges > 0) ? .working
            : waiting > 0 ? .waitingForDecision(waiting) : .idle
        return ProductionState(
            phase: phase,
            completedItems: workItems.filter { $0.status == .completed }.count,
            totalItems: workItems.count,
            activeItemTitle: workItems.first { $0.status == .active }?.title)
    }
}
