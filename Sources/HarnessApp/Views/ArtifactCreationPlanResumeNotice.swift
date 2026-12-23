import HarnessCore
import SwiftUI

struct ArtifactCreationPlanResumeNotice: View {
    let plan: ArtifactCreationPlan
    let onResume: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        InspectorNotice(title: "進行中の成果物計画", state: "\(plan.completedCount) / \(plan.targets.count)", lines: [plan.isFullyApplied
            ? "全ファイルを承認済みです。現在のソースをプロジェクト全体で検証できます。"
            : "次は\(plan.currentTarget?.relativePath ?? plan.nextTarget?.relativePath ?? "未対応ファイル")を独立した差分として再開します。"]) {
            Button(plan.isFullyApplied ? "最終検証" : "計画を再開", action: onResume)
            Button("計画記録を破棄", action: onDiscard).buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
    }
}
