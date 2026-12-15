import HarnessCore
import SwiftUI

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

/// One hairline strip under the top bar, in the redesign mock's grammar: pure black,
/// 1px rules, square corners, wide-tracked small labels, and colour only for
/// "in production" blue. State words only — no explanatory text on screen.
struct ProductionStatusBar: View {
    let state: ProductionState

    private static let productionBlue = Color(red: 0.34, green: 0.66, blue: 1.0) // mock .live #57a8ff

    var body: some View {
        HStack(spacing: 28) {
            stateLabel
            if state.totalItems > 0 {
                label("作業計画 \(state.completedItems) / \(state.totalItems)")
            }
            if let title = state.activeItemTitle {
                Text(title)
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Color(white: 0.85))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Color.black)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.16)).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var stateLabel: some View {
        switch state.phase {
        case .working:
            HStack(spacing: 7) {
                Circle().fill(Self.productionBlue).frame(width: 6, height: 6)
                Text("制作中")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Self.productionBlue)
            }
        case .waitingForDecision(let count):
            HStack(spacing: 7) {
                Circle().strokeBorder(Color.white, lineWidth: 1).frame(width: 6, height: 6)
                Text("確認待ち \(count) 件")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color.white)
            }
        case .idle:
            Text("待機中")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Color(white: 0.55))
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .light).monospacedDigit())
            .tracking(1.2)
            .foregroundStyle(Color(white: 0.62))
            .lineLimit(1)
    }
}
