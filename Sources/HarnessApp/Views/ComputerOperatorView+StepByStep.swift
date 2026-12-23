import HarnessCore
import SwiftUI

/// Computer Use stage 1 (2026-10-18): the agent looks at the App in front and acts one step at a time.
extension ComputerOperatorView {
    @ViewBuilder var stepByStep: some View {
        let use = store.computerUse
        if use.isRunning || !use.steps.isEmpty || use.outcome != nil {
            FactoryEntry(label: use.isRunning ? "一手ずつ操作 — Working" : "一手ずつ操作 — Log", spacing: 10) {
                Text(use.goal).factoryBody()
                VStack(spacing: 0) {
                    ForEach(Array(use.steps.enumerated()), id: \.offset) { index, step in
                        FactoryIndexLine(number: String(format: "%02d", index + 1), title: "\(step.action) → \(step.result)")
                    }
                }
                if let outcome = use.outcome { Text(outcome).factoryBody(dim: true) }
                if use.isRunning { FactoryLinks { Button("止める") { use.stop() } } }
            }
        }
        if let approval = use.pendingApproval {
            AgentApproval(agent: FactoryAgent.stepwise.name, action: approval.action, reason: approval.reason) { use.answer($0) }
        }
    }
}
