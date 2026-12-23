import HarnessCore
import SwiftUI

struct ArtifactCreationPlanPanel: View {
    @Bindable var session: FileChangeSession
    let onProgress: (ArtifactCreationPlan) -> Void

    @ViewBuilder
    var body: some View {
        if let plan = session.artifactPlan,
           let current = plan.currentTarget {
            FactoryPlanLine(label: "Plan — 段階的な成果物計画", done: plan.completedCount, total: plan.targets.count,
                            path: current.relativePath, status: statusDescription(plan),
                            next: session.canContinueArtifactPlan ? "次のファイル" : nil) {
                await session.continueToNextArtifactTarget()
                if let plan = session.artifactPlan { onProgress(plan) }
            }
        }
    }

    private func statusDescription(_ plan: ArtifactCreationPlan) -> String {
        if plan.isFullyApplied {
            return "全ファイルを承認しました。最後にプロジェクト全体を検証します。"
        }
        if session.isApplied {
            return "このファイルは承認済みです。次も独立した差分として確認します。"
        }
        return "一括保存は行いません。現在の1ファイルだけを作成します。"
    }
}
