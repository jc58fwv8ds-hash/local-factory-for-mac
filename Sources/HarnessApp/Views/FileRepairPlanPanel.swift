import HarnessCore
import SwiftUI

struct FileRepairPlanPanel: View {
    @Bindable var session: FileChangeSession
    let onProgress: (BuildRepairProgress) -> Void

    @ViewBuilder
    var body: some View {
        if let plan = session.repairPlan,
           let current = session.currentRepairTarget {
            FactoryPlanLine(label: "Repair — 段階的な修正計画", done: completedCount, total: plan.targets.count,
                            path: current.relativePath, status: statusDescription,
                            next: session.canContinueRepairPlan ? "次の未対応ファイル" : nil) {
                await session.continueToNextRepairTarget()
                if let progress = session.repairProgress { onProgress(progress) }
            }
        }
    }

    private var completedCount: Int {
        guard let plan = session.repairPlan else { return 0 }
        return plan.targets.filter { session.completedRepairTargetIDs.contains($0.id) }.count
    }

    private var statusDescription: String {
        if session.validation.report?.succeeded == true {
            return "再検証に合格しました。残りの旧診断は解消済みとして計画を終了できます。"
        }
        if session.validation.isRunning {
            return "保存した変更を検証中です。完了後に次の対象へ進めます。"
        }
        if session.isApplied, session.nextRepairTarget != nil {
            return "このファイルは承認済みです。次も別の差分として確認します。"
        }
        if session.isApplied {
            return "計画内の対象をすべて承認しました。再検証結果を確認してください。"
        }
        return "一括保存は行いません。このファイルの差分だけを先に承認します。"
    }
}

/// Where a plan of several files stands: how many are done, the file in turn, the way to the next one.
struct FactoryPlanLine: View {
    let label: String
    let done: Int
    let total: Int
    let path: String
    let status: String
    let next: String?
    let onNext: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label.uppercased()).factoryLabel().lineLimit(1)
                Spacer(minLength: 0)
                Text("\(done) / \(total)").factoryCaption().monospacedDigit()
            }
            HStack(spacing: 18) {
                Text(path).font(.system(size: 12, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if let next { Button(next) { Task { await onNext() } } }
            }
            Text(status).factoryCaption()
        }
        .padding(.vertical, 10)
        .factoryLine(.top).factoryLine(.bottom)
    }
}
