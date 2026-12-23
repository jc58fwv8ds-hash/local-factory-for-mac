import HarnessCore
import SwiftUI

struct RepairResumeNotice: View {
    let state: RepairResumeState
    let onResume: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        InspectorNotice(title: "中断中の修正計画", state: "\(state.completedCount) / \(state.targetPaths.count)",
                        lines: [state.currentPath, "ログやAI指示は保存していません。最新の状態を検証し直してから修正計画を作り直します。"].compactMap { $0 }) {
            Button("再検証して再開", action: onResume)
            Button("記録を破棄", action: onDiscard).buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
    }
}
