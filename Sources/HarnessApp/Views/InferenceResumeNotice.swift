import HarnessCore
import SwiftUI

struct InferenceResumeNotice: View {
    let checkpoint: ProjectOperationCheckpoint
    let canResume: Bool
    let onResume: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        FactoryEntry(label: "Factory — 中断したAI応答", note: checkpoint.updatedAt.formatted(.relative(presentation: .named))) {
            Text(resumeDescription).factoryBody(dim: true)
            Text("途中の回答やソース内容は保存していません。既存の指示も重複追加しません。").factoryCaption().padding(.top, 8)
            FactoryLinks {
                Button("同じ指示を再実行", action: onResume).disabled(!canResume)
                Button("記録を破棄", action: onDiscard).buttonStyle(.factoryLink(FactoryDesign.quiet))
            }
        }
    }

    private var resumeDescription: String {
        canResume
            ? "前回の生成は完了前に終了しました。保存済みの指示から最初から生成し直せます。"
            : "再実行するにはAIモデルを接続してください。保存済みの指示は会話に残っています。"
    }
}
