import HarnessCore
import SwiftUI

struct ArtifactPlanningResumeNotice: View {
    let checkpoint: ProjectOperationCheckpoint
    let onReopen: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        InspectorNotice(title: "中断した成果物計画の生成", state: checkpoint.updatedAt.factoryAgo,
                        lines: ["途中のAI出力と制作指示は複製していません。編集画面から目的を入力し直せます。"]) {
            Button("編集画面を開く", action: onReopen)
            Button("記録を破棄", action: onDiscard).buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
    }
}
