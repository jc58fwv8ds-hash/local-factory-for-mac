import HarnessCore
import SwiftUI

struct ValidationFailureAnalysisView: View {
    let analysis: BuildFailureAnalysis
    let onRequestRepair: (BuildRepairPlan, BuildRepairTarget) -> Void

    var body: some View {
        FactoryEntry(label: "Failure — 失敗ログの解析") {
            if let plan = analysis.repairPlan {
                Text("\(plan.targets.count)ファイル・\(analysis.diagnostics.count)件を、1ファイルずつ承認できる修正計画にしました。").factoryBody()
                ForEach(plan.targets.prefix(5)) { targetRow($0, plan: plan) }
                if plan.targets.count > 5 || plan.unresolvedErrorCount > 0 {
                    Text(remainingDescription(plan)).factoryCaption().padding(.top, 10)
                }
            } else {
                Text("編集対象を安全に特定できませんでした。生ログを確認し、必要ならファイル編集を手動で開いてください。").factoryBody()
            }
        }
    }

    private func targetRow(_ target: BuildRepairTarget, plan: BuildRepairPlan) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(target.relativePath)
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                    .lineLimit(1).truncationMode(.middle)
                Text(targetSummary(target)).factoryCaption().lineLimit(2)
            }
            Spacer(minLength: 0)
            Button("修正") { onRequestRepair(plan, target) }
        }
        .padding(.vertical, 9)
        .factoryLine(.bottom)
    }

    private func targetSummary(_ target: BuildRepairTarget) -> String {
        let count = "診断\(target.diagnostics.count)件"
        guard let first = target.diagnostics.first else { return count }
        let location = first.line.map { "行\($0)" } ?? "位置不明"
        return "\(count)・\(location): \(first.message)"
    }

    private func remainingDescription(_ plan: BuildRepairPlan) -> String {
        var parts: [String] = []
        if plan.targets.count > 5 {
            parts.append("ほか\(plan.targets.count - 5)ファイル")
        }
        if plan.unresolvedErrorCount > 0 {
            parts.append("対象外・位置不明・表示上限\(plan.unresolvedErrorCount)件")
        }
        return parts.joined(separator: "・")
    }
}
